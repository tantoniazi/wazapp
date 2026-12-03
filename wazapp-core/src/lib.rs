//! wazapp-core — Shared Rust core for WhatsApp Web linked device protocol
//!
//! Implements the Noise XX handshake, QR pairing, and E2E messaging for WhatsApp Web.
//! Exposes a stable C ABI (`wz_*`) for consumption by Harmattan QML (Qt4) and Tauri desktop.

pub mod crypto;
pub mod ffi;
pub mod protocol;
pub mod session;
pub mod store;
pub mod proto {
    include!(concat!(env!("OUT_DIR"), "/whatsapp.rs"));

    /// Binary node codec (WhatsApp tree format).
    pub mod node;

    #[cfg(test)]
    mod tests_envelope;
}

use std::sync::OnceLock;

use tracing::info;

static SESSION_MANAGER: OnceLock<session::SessionManager> = OnceLock::new();
static TOKIO_RUNTIME: OnceLock<tokio::runtime::Runtime> = OnceLock::new();

/// Get or create the Tokio runtime.
fn get_runtime() -> &'static tokio::runtime::Runtime {
    TOKIO_RUNTIME.get_or_init(|| {
        tokio::runtime::Builder::new_multi_thread()
            .worker_threads(2)
            .enable_all()
            .build()
            .expect("Failed to create Tokio runtime")
    })
}

/// Initialize the core library (called once at process start).
/// Returns 0 on success, negative error code on failure.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wz_init() -> i32 {
    // Debug: write to a file to confirm this function is called
    let _ = std::fs::write("/tmp/wazapp_init_called.txt", "wz_init called\n");
    
    // Initialize tracing with file output for debugging
    let log_dir = dirs::data_local_dir()
        .unwrap_or_else(|| std::path::PathBuf::from("/tmp"))
        .join("wazapp");
    std::fs::create_dir_all(&log_dir).ok();
    let log_file = log_dir.join("wazapp-core.log");
    
    let file_appender = tracing_appender::rolling::daily(log_dir, "wazapp-core.log");
    let (non_blocking, _guard) = tracing_appender::non_blocking(file_appender);
    
    let _ = tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::from_default_env())
        .with_writer(non_blocking)
        .try_init();

    info!("wazapp-core initializing, log file: {:?}", log_file);

    // Initialize Tokio runtime
    let _ = get_runtime();

    match session::SessionManager::new() {
        Ok(mgr) => {
            if SESSION_MANAGER.set(mgr).is_err() {
                tracing::error!("SessionManager already initialized");
                return -1;
            }
            0
        }
        Err(e) => {
            tracing::error!("Failed to init SessionManager: {}", e);
            -2
        }
    }
}

/// Start a WhatsApp session (QR pairing or resume existing).
/// `callback` receives events: (event_type, session_id, payload) where event_type: 1=QR code (data: base64 PNG), 2=connected, 3=message received, 4=error.
/// Returns session ID (>=0) or negative error code.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wz_start(
    callback: extern "C" fn(u32, i32, *const libc::c_char),
    device_name: *const libc::c_char,
) -> i32 {
    let device_name = if device_name.is_null() {
        "WazApp".to_string()
    } else {
        unsafe { std::ffi::CStr::from_ptr(device_name) }
            .to_string_lossy()
            .into_owned()
    };

    let mgr = match SESSION_MANAGER.get() {
        Some(m) => m,
        None => return -10, // not initialized
    };

    // Run the start_session on the Tokio runtime (it spawns tasks internally)
    let rt = get_runtime();
    match rt.block_on(async { mgr.start_session(device_name, callback) }) {
        Ok(sid) => sid as i32,
        Err(e) => {
            tracing::error!("wz_start failed: {}", e);
            -3
        }
    }
}

/// Send a text message in an active session.
/// Returns 0 on success, negative error code on failure.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wz_send(
    session_id: i32,
    jid: *const libc::c_char,
    text: *const libc::c_char,
) -> i32 {
    if jid.is_null() || text.is_null() {
        return -20;
    }

    let jid = unsafe { std::ffi::CStr::from_ptr(jid) }.to_string_lossy().into_owned();
    let text = unsafe { std::ffi::CStr::from_ptr(text) }.to_string_lossy().into_owned();

    let mgr = match SESSION_MANAGER.get() {
        Some(m) => m,
        None => return -10,
    };

    // Run the send_message on the Tokio runtime
    let rt = get_runtime();
    match rt.block_on(async { mgr.send_message(session_id as u32, &jid, &text) }) {
        Ok(_) => 0,
        Err(e) => {
            tracing::error!("wz_send failed: {}", e);
            -4
        }
    }
}

/// Stop a session and clean up.
/// Returns 0 on success, negative error code on failure.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wz_stop(session_id: i32) -> i32 {
    let mgr = match SESSION_MANAGER.get() {
        Some(m) => m,
        None => return -10,
    };

    // Run the stop_session on the Tokio runtime
    let rt = get_runtime();
    match rt.block_on(async { mgr.stop_session(session_id as u32) }) {
        Ok(_) => 0,
        Err(e) => {
            tracing::error!("wz_stop failed: {}", e);
            -5
        }
    }
}

/// Shutdown the core library (called at process exit).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wz_shutdown() -> i32 {
    info!("wazapp-core shutting down");
    
    // Note: We can't easily shutdown the runtime from a static reference
    // The runtime will be dropped when the process exits
    // For clean shutdown, we'd need to use a different pattern
    
    0
}

/// Check if a saved session exists for the given session ID (or any session if 0).
/// Returns 1 if session exists, 0 if not, negative error code on failure.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wz_has_session(session_id: i32) -> i32 {
    let mgr = match SESSION_MANAGER.get() {
        Some(m) => m,
        None => return -10,
    };
    
    let rt = get_runtime();
    match rt.block_on(async {
        if session_id == 0 {
            // Check if ANY session exists
            let sessions = mgr.sessions.lock().unwrap();
            Ok(!sessions.is_empty() || mgr.store.has_session(1).unwrap_or(false))
        } else {
            mgr.store.has_session(session_id as u32)
        }
    }) {
        Ok(true) => 1,
        Ok(false) => 0,
        Err(e) => {
            tracing::error!("wz_has_session failed: {}", e);
            -6
        }
    }
}

/// Resume a saved session (load Noise keys and reconnect without QR).
/// Returns session ID (>=0) or negative error code.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wz_resume_session(
    callback: extern "C" fn(u32, i32, *const libc::c_char),
    device_name: *const libc::c_char,
    session_id: i32,
) -> i32 { unsafe {
    let device_name = if device_name.is_null() {
        "WazApp".to_string()
    } else {
        std::ffi::CStr::from_ptr(device_name).to_string_lossy().into_owned()
    };

    let mgr = match SESSION_MANAGER.get() {
        Some(m) => m,
        None => return -10,
    };

    let rt = get_runtime();
    match rt.block_on(async { mgr.resume_session(session_id as u32, device_name, callback) }) {
        Ok(sid) => sid as i32,
        Err(e) => {
            tracing::error!("wz_resume_session failed: {}", e);
            -7
        }
    }
}}

/// Get library version string (static lifetime).
#[unsafe(no_mangle)]
pub extern "C" fn wz_version() -> *const libc::c_char {
    const VERSION: &str = concat!(env!("CARGO_PKG_VERSION"), "\0");
    VERSION.as_ptr() as *const libc::c_char
}