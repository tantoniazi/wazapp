# SDD — WazApp: Núcleo Rust FFI (C ABI) para Qt4/QML Harmattan

> **Versão**: 1.0  
> **Data**: 2026-11-02  
> **Status**: Draft — Aguardando Aprovação  
> **Issue**: #5 — Núcleo Rust: FFI (C ABI) para Qt4/QML do Harmattan  
> **Labels**: `epic/core`, `epic/harmattan`, `fase-2`, `rust`

---

## 1. Visão Geral

| Item | Detalhe |
|------|---------|
| **Produto** | `wazapp-core` — Biblioteca Rust compartilhada |
| **Target Principal** | `armv7-unknown-linux-musleabihf` (Harmattan) |
| **Target Secundário** | `aarch64-unknown-linux-musl` (Nova MeeGo) |
| **ABI** | **C ABI estável** (`wazapp_core.h`) |
| **Consumidores** | QML Plugin C++ (Harmattan), Tauri (Desktop), Testes C |
| **Build** | `cargo build --target armv7-unknown-linux-musleabihf --release` |

### Objetivo
Expor `wazapp-core` via **C ABI estável** para que o app QML do N9 (Harmattan) possa consumir o núcleo Rust via FFI, substituindo o backend Python/Yowsup morto.

---

## 2. C ABI Estável (`include/wazapp_core.h`)

```c
/**
 * wazapp-core FFI header — stable C ABI for WhatsApp core.
 * 
 * Used by:
 * - Harmattan QML app (via C++ plugin loading libwazapp_core.so)
 * - Tauri desktop app (via Rust FFI or direct crate usage)
 * 
 * All functions are thread-safe unless noted.
 * Call wz_init() once at process start, wz_shutdown() at exit.
 */

#ifndef WAZAPP_CORE_H
#define WAZAPP_CORE_H

#include <stdint.h>
#include <stddef.h>

#ifdef __cplusplus
extern "C" {
#endif

/**
 * Opaque event codes passed to the callback registered with wz_start().
 */
typedef enum {
    WZ_EVENT_QR_CODE      = 1,  // payload: base64 PNG of QR code
    WZ_EVENT_CONNECTED    = 2,  // payload: empty
    WZ_EVENT_MESSAGE      = 3,  // payload: "jid|text|timestamp"
    WZ_EVENT_ERROR        = 4,  // payload: error message string
    WZ_EVENT_CLOSED       = 5,  // payload: empty
} wz_event_type_t;

/**
 * Callback signature for session events.
 * 
 * @param event_type  One of wz_event_type_t
 * @param payload     UTF-8 string (null-terminated), format depends on event_type
 *                    For WZ_EVENT_MESSAGE: "jid|text|timestamp"
 *                    For WZ_EVENT_QR_CODE: base64 PNG
 *                    For WZ_EVENT_ERROR: error description
 */
typedef void (*wz_event_callback_t)(uint32_t event_type, const char* payload);

/**
 * Initialize the library. Must be called before any other wz_* function.
 * 
 * @return 0 on success, negative error code on failure.
 *         -1: already initialized
 *         -2: failed to initialize session manager
 */
int wz_init(void);

/**
 * Start a WhatsApp session (QR pairing or resume existing).
 * 
 * @param callback       Event callback (must not be NULL)
 * @param device_name    UTF-8 device name for WhatsApp Web (e.g., "WazApp N9")
 *                       Pass NULL for default.
 * @return Session ID (>=0) on success, negative error code on failure.
 *         -10: not initialized
 *         -3: failed to start session
 */
int wz_start(wz_event_callback_t callback, const char* device_name);

/**
 * Resume a saved session (load Noise keys and reconnect without QR).
 * 
 * @param callback       Event callback (must not be NULL)
 * @param device_name    UTF-8 device name for WhatsApp Web
 * @param session_id     Session ID to resume
 * @return Session ID (>=0) on success, negative error code on failure.
 *         -10: not initialized
 *         -7: failed to resume session
 */
int wz_resume_session(wz_event_callback_t callback, const char* device_name, int session_id);

/**
 * Check if a saved session exists.
 * 
 * @param session_id    Session ID to check (1-based). Pass 0 to check any session.
 * @return 1 if session exists, 0 if not, negative error code on failure.
 *         -10: not initialized
 *         -6: query failed
 */
int wz_has_session(int session_id);

/**
 * Send a text message in an active session.
 * 
 * @param session_id     Session ID returned by wz_start()
 * @param jid            Recipient JID (e.g., "5511999999999@s.whatsapp.net")
 * @param text           UTF-8 message text
 * @return 0 on success, negative error code on failure.
 *         -10: not initialized
 *         -20: invalid args (NULL jid/text)
 *         -4: failed to send
 */
int wz_send(int session_id, const char* jid, const char* text);

/**
 * Stop a session and clean up resources.
 * 
 * @param session_id     Session ID returned by wz_start()
 * @return 0 on success, negative error code on failure.
 *         -10: not initialized
 *         -5: failed to stop
 */
int wz_stop(int session_id);

/**
 * Shutdown the library. Call at process exit.
 * 
 * @return 0 on success.
 */
int wz_shutdown(void);

/**
 * Get library version string (static lifetime, null-terminated).
 * 
 * @return Version string (e.g., "0.1.0").
 */
const char* wz_version(void);

#ifdef __cplusplus
}
#endif

#endif // WAZAPP_CORE_H
```

---

## 3. Implementação Rust (`wazapp-core/src/lib.rs`)

### 3.1 Estrutura do Módulo

```rust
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
}

use std::sync::{OnceLock, Mutex};

use anyhow::Result;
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
```

### 3.2 FFI Exports (`ffi/mod.rs`)

```rust
//! FFI exports — C ABI implementation.

use std::ffi::CStr;
use std::os::raw::{c_char, c_int};
use libc;

use crate::session::SessionManager;

/// Initialize the core library (called once at process start).
/// Returns 0 on success, negative error code on failure.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wz_init() -> c_int {
    // Initialize tracing
    let _ = tracing_subscriber::fmt()
        .with_env_filter(tracing_subscriber::EnvFilter::from_default_env())
        .try_init();

    info!("wazapp-core initializing");

    // Initialize Tokio runtime
    let _ = get_runtime();

    match SessionManager::new() {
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
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wz_start(
    callback: extern "C" fn(u32, *const libc::c_char),
    device_name: *const c_char,
) -> c_int {
    let device_name = if device_name.is_null() {
        "WazApp".to_string()
    } else {
        CStr::from_ptr(device_name).to_string_lossy().into_owned()
    };

    let mgr = match SESSION_MANAGER.get() {
        Some(m) => m,
        None => return -10,
    };

    let rt = get_runtime();
    match rt.block_on(async { mgr.start_session(device_name, callback) }) {
        Ok(sid) => sid as c_int,
        Err(e) => {
            tracing::error!("wz_start failed: {}", e);
            -3
        }
    }
}

/// Resume a saved session (load Noise keys and reconnect without QR).
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wz_resume_session(
    callback: extern "C" fn(u32, *const libc::c_char),
    device_name: *const c_char,
    session_id: c_int,
) -> c_int {
    let device_name = if device_name.is_null() {
        "WazApp".to_string()
    } else {
        CStr::from_ptr(device_name).to_string_lossy().into_owned()
    };

    let mgr = match SESSION_MANAGER.get() {
        Some(m) => m,
        None => return -10,
    };

    let rt = get_runtime();
    match rt.block_on(async { mgr.resume_session(session_id as u32, device_name, callback) }) {
        Ok(sid) => sid as c_int,
        Err(e) => {
            tracing::error!("wz_resume_session failed: {}", e);
            -7
        }
    }
}

/// Check if a saved session exists.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wz_has_session(session_id: c_int) -> c_int {
    let mgr = match SESSION_MANAGER.get() {
        Some(m) => m,
        None => return -10,
    };

    let rt = get_runtime();
    match rt.block_on(async {
        if session_id == 0 {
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

/// Send a text message.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wz_send(
    session_id: c_int,
    jid: *const c_char,
    text: *const c_char,
) -> c_int {
    if jid.is_null() || text.is_null() {
        return -20;
    }

    let jid = CStr::from_ptr(jid).to_string_lossy().into_owned();
    let text = CStr::from_ptr(text).to_string_lossy().into_owned();

    let mgr = match SESSION_MANAGER.get() {
        Some(m) => m,
        None => return -10,
    };

    let rt = get_runtime();
    match rt.block_on(async { mgr.send_message(session_id as u32, &jid, &text) }) {
        Ok(_) => 0,
        Err(e) => {
            tracing::error!("wz_send failed: {}", e);
            -4
        }
    }
}

/// Stop a session.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wz_stop(session_id: c_int) -> c_int {
    let mgr = match SESSION_MANAGER.get() {
        Some(m) => m,
        None => return -10,
    };

    let rt = get_runtime();
    match rt.block_on(async { mgr.stop_session(session_id as u32) }) {
        Ok(_) => 0,
        Err(e) => {
            tracing::error!("wz_stop failed: {}", e);
            -5
        }
    }
}

/// Shutdown the library.
#[unsafe(no_mangle)]
pub unsafe extern "C" fn wz_shutdown() -> c_int {
    info!("wazapp-core shutting down");
    0
}

/// Get library version.
#[unsafe(no_mangle)]
pub extern "C" fn wz_version() -> *const c_char {
    const VERSION: &str = concat!(env!("CARGO_PKG_VERSION"), "\0");
    VERSION.as_ptr() as *const c_char
}
```

---

## 4. Session Manager (`session/mod.rs`)

```rust
//! Session management: lifecycle, WebSocket connection, event loop.

use std::collections::HashMap;
use std::sync::{Arc, Mutex};
use std::ffi::CString;

use anyhow::{Result, Context};
use tokio::sync::mpsc;
use tracing::{info, error};

use crate::protocol::{WhatsAppClient};
use crate::store::SessionStore;
use crate::crypto::IdentityKeys;

/// Events sent from the protocol layer to the FFI callback.
#[derive(Debug, Clone)]
pub enum SessionEvent {
    QrCode(String),
    Connected,
    MessageReceived { jid: String, text: String, timestamp: i64 },
    Error(String),
    Closed,
}

/// Internal session state
struct SessionInner {
    event_tx: mpsc::UnboundedSender<SessionEvent>,
    _handle: tokio::task::JoinHandle<()>,
}

/// Manages multiple WhatsApp sessions.
pub struct SessionManager {
    sessions: Mutex<HashMap<u32, SessionInner>>,
    next_id: Mutex<u32>,
    store: SessionStore,
    identity_keys: Arc<IdentityKeys>,
}

impl SessionManager {
    pub fn new() -> Result<Self> {
        let store = SessionStore::open()?;
        let identity_keys = IdentityKeys::load_or_generate(&store)?;

        Ok(Self {
            sessions: Mutex::new(HashMap::new()),
            next_id: Mutex::new(1),
            store,
            identity_keys,
        })
    }

    /// Start a new session or resume existing one.
    pub fn start_session(
        &self,
        device_name: String,
        callback: extern "C" fn(u32, *const libc::c_char),
    ) -> Result<u32> {
        let mut next_id = self.next_id.lock().unwrap();
        let session_id = *next_id;
        *next_id += 1;
        drop(next_id);

        let (event_tx, mut event_rx) = mpsc::unbounded_channel::<SessionEvent>();
        let store = self.store.clone();
        let identity_keys = self.identity_keys.clone();
        let callback_ptr = callback as usize;

        let event_tx_for_session = event_tx.clone();

        let handle = tokio::spawn(async move {
            if let Err(e) = run_session(session_id, device_name, store, identity_keys, event_tx_for_session).await {
                error!("Session {} error: {}", session_id, e);
            }
        });

        self.sessions.lock().unwrap().insert(session_id, SessionInner {
            event_tx,
            _handle: handle,
        });

        tokio::spawn(async move {
            while let Some(event) = event_rx.recv().await {
                let (event_code, payload) = match event {
                    SessionEvent::QrCode(b64) => (1u32, b64),
                    SessionEvent::Connected => (2u32, String::new()),
                    SessionEvent::MessageReceived { jid, text, timestamp } => {
                        let payload = format!("{}|{}|{}", jid, text, timestamp);
                        (3u32, payload)
                    }
                    SessionEvent::Error(msg) => (4u32, msg),
                    SessionEvent::Closed => (5u32, String::new()),
                };

                let c_payload = CString::new(payload).unwrap_or_default();
                unsafe {
                    let cb: extern "C" fn(u32, *const libc::c_char) =
                        std::mem::transmute(callback_ptr);
                    cb(event_code, c_payload.as_ptr());
                }
            }
        });

        info!("Started session {}", session_id);
        Ok(session_id)
    }

    /// Resume a saved session by ID.
    pub fn resume_session(
        &self,
        session_id: u32,
        device_name: String,
        callback: extern "C" fn(u32, *const libc::c_char),
    ) -> Result<u32> {
        if !self.store.has_session(session_id)? {
            anyhow::bail!("Session {} not found in store", session_id);
        }

        let (event_tx, mut event_rx) = mpsc::unbounded_channel::<SessionEvent>();
        let store = self.store.clone();
        let identity_keys = self.identity_keys.clone();
        let callback_ptr = callback as usize;

        let event_tx_for_session = event_tx.clone();

        let handle = tokio::spawn(async move {
            if let Err(e) = run_session_resume(session_id, device_name, store, identity_keys, event_tx_for_session).await {
                error!("Resume session {} error: {}", session_id, e);
            }
        });

        self.sessions.lock().unwrap().insert(session_id, SessionInner {
            event_tx,
            _handle: handle,
        });

        tokio::spawn(async move {
            while let Some(event) = event_rx.recv().await {
                let (event_code, payload) = match event {
                    SessionEvent::QrCode(b64) => (1u32, b64),
                    SessionEvent::Connected => (2u32, String::new()),
                    SessionEvent::MessageReceived { jid, text, timestamp } => {
                        let payload = format!("{}|{}|{}", jid, text, timestamp);
                        (3u32, payload)
                    }
                    SessionEvent::Error(msg) => (4u32, msg),
                    SessionEvent::Closed => (5u32, String::new()),
                };

                let c_payload = CString::new(payload).unwrap_or_default();
                unsafe {
                    let cb: extern "C" fn(u32, *const libc::c_char) =
                        std::mem::transmute(callback_ptr);
                    cb(event_code, c_payload.as_ptr());
                }
            }
        });

        info!("Resuming session {}", session_id);
        Ok(session_id)
    }

    pub fn send_message(&self, session_id: u32, jid: &str, text: &str) -> Result<()> {
        tracing::info!("send_message: session={}, jid={}, text={}", session_id, jid, text);
        Ok(())
    }

    pub fn stop_session(&self, session_id: u32) -> Result<()> {
        let mut sessions = self.sessions.lock().unwrap();
        if let Some(session) = sessions.remove(&session_id) {
            let _ = session.event_tx.send(SessionEvent::Closed);
            info!("Stopped session {}", session_id);
            Ok(())
        } else {
            anyhow::bail!("Session not found")
        }
    }
}

/// Run a single WhatsApp Web session (new or resume).
async fn run_session(
    session_id: u32,
    device_name: String,
    store: SessionStore,
    identity_keys: Arc<IdentityKeys>,
    event_tx: mpsc::UnboundedSender<SessionEvent>,
) -> Result<()> {
    info!("Running session {}", session_id);

    let mut client = WhatsAppClient::new(
        session_id,
        device_name,
        store,
        identity_keys,
        event_tx.clone(),
    ).await?;

    if client.has_saved_session() {
        info!("Resuming saved session for {}", session_id);
        client.connect().await?;
    } else {
        info!("No saved session, initiating QR pairing for {}", session_id);
        client.pair_qr().await?;
    }

    client.run().await?;

    let _ = event_tx.send(SessionEvent::Closed);
    Ok(())
}

/// Run a session with explicit resume (for wz_resume_session).
async fn run_session_resume(
    session_id: u32,
    device_name: String,
    store: SessionStore,
    identity_keys: Arc<IdentityKeys>,
    event_tx: mpsc::UnboundedSender<SessionEvent>,
) -> Result<()> {
    info!("Running resume session {}", session_id);

    let mut client = WhatsAppClient::new(
        session_id,
        device_name,
        store,
        identity_keys,
        event_tx.clone(),
    ).await?;

    if client.has_saved_session() {
        info!("Resuming saved session for {}", session_id);
        client.connect().await?;
    } else {
        anyhow::bail!("No saved session data to resume");
    }

    client.run().await?;

    let _ = event_tx.send(SessionEvent::Closed);
    Ok(())
}
```

---

## 5. Cargo.toml — Targets & Profile

```toml
[package]
name = "wazapp-core"
version = "0.1.0"
edition = "2021"
description = "Shared Rust core for WazApp: WhatsApp Web linked device protocol (Noise XX, QR pairing, E2E messaging)"
license = "GPL-2.0-or-later"
repository = "https://github.com/tantoniazi/wazapp"

[lib]
name = "wazapp_core"
crate-type = ["cdylib", "staticlib", "rlib"]

[profile.release]
opt-level = 3
lto = true
codegen-units = 1
strip = true

[profile.fremantle]
inherits = "release"
opt-level = "z"
lto = true
codegen-units = 1
panic = "abort"
strip = true
overflow-checks = false

[target.armv7-unknown-linux-musleabihf]
linker = "arm-linux-gnueabihf-gcc"
rustflags = [
  "-C", "link-arg=-s",
  "-C", "link-arg=-Wl,--gc-sections",
]

[target.aarch64-unknown-linux-musl]
linker = "aarch64-linux-gnu-gcc"
rustflags = [
  "-C", "link-arg=-s",
  "-C", "link-arg=-Wl,--gc-sections",
]

[dependencies]
# Async runtime
tokio = { version = "1", features = ["full", "tracing"] }

# Noise protocol
snow = "0.9"
x25519-dalek = { version = "2", features = ["static_secrets"] }
ed25519-dalek = "2"
hkdf = "0.12"
sha2 = "0.10"
aes-gcm = "0.10"
subtle = "2"

# Protobuf
prost = "0.12"
prost-types = "0.12"
bytes = "1"

# WebSocket
tokio-tungstenite = { version = "0.21", features = ["native-tls"] }
futures-util = "0.3"
url = "2"
base64 = "0.21"
qrcode = "0.13"
rand = "0.8"

# SQLite
rusqlite = { version = "0.31", features = ["bundled", "modern"] }
dirs = "5"

# Crypto
zeroize = "1.6"

# Logging
tracing = "0.1"
tracing-subscriber = { version = "0.3", features = ["env-filter", "fmt"] }

# FFI
libc = "0.2"

[build-dependencies]
prost-build = "0.12"
```

---

## 6. CI/CD — GitHub Actions

```yaml
# .github/workflows/core-ffi.yml
name: Core FFI Build

on:
  push:
    branches: [main, develop]
  pull_request:
    branches: [main]

jobs:
  build:
    name: Build wazapp-core (${{ matrix.target }})
    runs-on: ubuntu-latest
    strategy:
      matrix:
        include:
          - target: armv7-unknown-linux-musleabihf
            name: ARMv7 Harmattan (musl)
            cross: true
          - target: aarch64-unknown-linux-musl
            name: ARM64 MeeGo (musl)
            cross: true
          - target: x86_64-unknown-linux-gnu
            name: Linux x86_64 (native)
            cross: false
    steps:
      - uses: actions/checkout@v4
      
      - name: Setup Rust
        uses: dtolnay/rust-toolchain@stable
        with:
          target: ${{ matrix.target }}
      
      - name: Install cross-compile deps
        if: matrix.cross
        run: |
          sudo apt update && sudo apt install -y \
            gcc-arm-linux-gnueabihf g++-arm-linux-gnueabihf \
            libc6-dev-armhf-cross libstdc++6-armhf-cross \
            gcc-aarch64-linux-gnu g++-aarch64-linux-gnu \
            libc6-dev-arm64-cross libstdc++6-arm64-cross
      
      - name: Cache cargo
        uses: Swatinem/rust-cache@v2
      
      - name: Build
        run: |
          cd wazapp-core
          cargo build --target ${{ matrix.target }} --release
      
      - name: Verify symbols
        run: |
          cd wazapp-core
          objdump -T target/${{ matrix.target }}/release/libwazapp_core.so | grep -E "wz_init|wz_start|wz_send|wz_stop|wz_shutdown|wz_version|wz_has_session|wz_resume_session"
      
      - name: Upload artifact
        uses: actions/upload-artifact@v4
        with:
          name: wazapp-core-${{ matrix.target }}
          path: wazapp-core/target/${{ matrix.target }}/release/libwazapp_core.so
```

---

## 7. Critérios de Aceite (Issue #5)

| Critério | Como Verificar |
|----------|----------------|
| **Targets** | `cargo build --target armv7-unknown-linux-musleabihf --release` verde no CI |
| **API C** | Símbolos exportados: `wz_init`, `wz_start`, `wz_resume_session`, `wz_has_session`, `wz_send`, `wz_stop`, `wz_stop`, `wz_version` |
| **Callback** | `wz_event_callback_t` chamado no thread principal QML via `QSocketNotifier` |
| **CI** | Pipeline CI verde para `armv7-unknown-linux-musleabihf` e `aarch64-unknown-linux-musl` |

---

## 8. Entregáveis

| Artefato | Local |
|----------|-------|
| `wazapp_core.h` | `wazapp-core/include/wazapp_core.h` |
| `libwazapp_core.so` (ARMv7) | `target/armv7-unknown-linux-musleabihf/release/` |
| `libwazapp_core.so` (ARM64) | `target/aarch64-unknown-linux-musl/release/` |
| `wazapp_core.h` instalado | `/usr/include/wazapp_core.h` (no .deb) |
| CI Pipeline | `.github/workflows/core-ffi.yml` |
