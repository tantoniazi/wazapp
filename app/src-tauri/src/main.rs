// WazApp - Tauri 2 + wazapp-core integration
// Desktop WhatsApp Web linked device client

use std::collections::HashMap;
use std::env;
use std::path::PathBuf;
use std::sync::OnceLock;
use std::time::Duration;

use tauri::{
    AppHandle, Emitter, Listener, Manager, State, WebviewUrl, WebviewWindowBuilder,
    menu::{Menu, MenuItem},
    tray::TrayIconBuilder,
    WindowEvent,
};
use tauri_plugin_notification::{Notification, NotificationExt};
use serde::{Deserialize, Serialize};
use wazapp_core::{wz_init, wz_start, wz_send, wz_stop, wz_shutdown, wz_version};

static SESSION_CALLBACKS: OnceLock<tokio::sync::Mutex<HashMap<i32, tauri::AppHandle>>> = OnceLock::new();

// Profile management for isolated WebView data directories
fn get_profile_dir(profile: Option<&str>) -> PathBuf {
    let base = dirs::data_local_dir().unwrap_or_else(|| PathBuf::from("/tmp"));
    let profile_name = profile.unwrap_or("default");
    base.join("wazapp").join("profiles").join(profile_name)
}

// JavaScript to inject for QR code detection
const QR_DETECTION_SCRIPT: &str = r#"
(function() {
    'use strict';
    
    // Function to find and extract QR code from WhatsApp Web
    function findQRCode() {
        // WhatsApp Web QR code is typically in a canvas or img element
        // Try multiple selectors as WhatsApp Web may change
        const selectors = [
            'canvas[aria-label="Scan me!"]',
            'canvas[data-ref]',
            'div[data-testid="qr-canvas"] canvas',
            'div._19vo_ canvas',
            'canvas',
            'img[alt*="QR"]',
            'img[src*="data:image"]'
        ];
        
        for (const selector of selectors) {
            const elements = document.querySelectorAll(selector);
            for (const el of elements) {
                if (el.tagName === 'CANVAS') {
                    try {
                        const dataUrl = el.toDataURL('image/png');
                        if (dataUrl && dataUrl.length > 100) {
                            // Extract base64 part
                            const base64 = dataUrl.split(',')[1];
                            if (base64 && base64.length > 100) {
                                return base64;
                            }
                        }
                    } catch (e) {
                        // Cross-origin or other error, continue
                    }
                } else if (el.tagName === 'IMG') {
                    const src = el.src;
                    if (src && src.startsWith('data:image')) {
                        const base64 = src.split(',')[1];
                        if (base64 && base64.length > 100) {
                            return base64;
                        }
                    }
                }
            }
        }
        return null;
    }
    
    // Function to check if we're on the QR screen
    function isQRScreen() {
        const indicators = [
            'div[data-testid="qr-code"]',
            'div._19vo_',
            'canvas[aria-label="Scan me!"]',
            'div[aria-label*="QR"]',
            'div:contains("Scan me")',
            'div:contains("Escaneie")',
            'div:contains("Escanee")'
        ];
        
        for (const indicator of indicators) {
            if (document.querySelector(indicator)) {
                return true;
            }
        }
        return false;
    }
    
    // Function to check if connected (chat list visible)
    function isConnected() {
        const indicators = [
            'div[data-testid="chat-list"]',
            'div[data-testid="conversation-list"]',
            'div._1Oe6M',
            'div[aria-label*="Chat list"]',
            'div[aria-label*="Lista de conversas"]'
        ];
        
        for (const indicator of indicators) {
            if (document.querySelector(indicator)) {
                return true;
            }
        }
        return false;
    }
    
    // Function to get unread count from badge
    function getUnreadCount() {
        const badgeSelectors = [
            'span[data-testid="unread-count"]',
            'span._2H6nH',
            'span[aria-label*="unread"]',
            'span[aria-label*="não lida"]',
            'span[aria-label*="no leída"]'
        ];
        
        for (const selector of badgeSelectors) {
            const badges = document.querySelectorAll(selector);
            let total = 0;
            for (const badge of badges) {
                const text = badge.textContent || badge.getAttribute('aria-label') || '';
                const match = text.match(/\d+/);
                if (match) {
                    total += parseInt(match[0], 10);
                }
            }
            if (total > 0) return total;
        }
        return 0;
    }
    
    // Emit event to Tauri
    function emitEvent(type, data) {
        if (window.__TAURI_IPC__) {
            window.__TAURI_IPC__.postMessage({
                type: 'wazapp-webview-event',
                payload: { type, data }
            });
        }
    }
    
    // Main detection loop
    let lastQR = null;
    let lastConnected = false;
    let lastUnread = 0;
    
    function checkState() {
        // Check for QR code
        if (isQRScreen()) {
            const qr = findQRCode();
            if (qr && qr !== lastQR) {
                lastQR = qr;
                emitEvent('qrCode', qr);
            }
        } else {
            lastQR = null;
        }
        
        // Check connection status
        const connected = isConnected();
        if (connected !== lastConnected) {
            lastConnected = connected;
            emitEvent(connected ? 'connected' : 'disconnected', {});
        }
        
        // Check unread count (badge)
        const unread = getUnreadCount();
        if (unread !== lastUnread) {
            lastUnread = unread;
            emitEvent('badgeUpdate', { count: unread });
        }
    }
    
    // Start checking immediately and then periodically
    checkState();
    setInterval(checkState, 2000);
    
    // Also listen for mutations to catch dynamic content
    const observer = new MutationObserver(() => {
        checkState();
    });
    
    observer.observe(document.body, {
        childList: true,
        subtree: true,
        attributes: true,
        attributeFilter: ['src', 'data-ref', 'aria-label']
    });
})();
"#;

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "type", content = "data")]
enum WazAppEvent {
    QrCode { base64: String },
    Connected { session_id: i32 },
    Message { session_id: i32, jid: String, text: String, timestamp: i64 },
    Error { session_id: i32, error: String },
    Closed { session_id: i32 },
    Disconnected,
    BadgeUpdate { count: i32 },
}

struct WazAppState {
    profile: String,
}

impl WazAppState {
    fn new(profile: String) -> Self {
        Self { profile }
    }
}

#[tauri::command]
async fn wazapp_init(_state: State<'_, WazAppState>) -> Result<i32, String> {
    // Initialize wazapp-core
    let result = unsafe { wz_init() };
    
    if result == 0 {
        // Initialize callbacks map
        SESSION_CALLBACKS.get_or_init(|| tokio::sync::Mutex::new(HashMap::new()));
        Ok(0)
    } else {
        Err(format!("Failed to initialize wazapp-core: {}", result))
    }
}

#[tauri::command]
async fn wazapp_has_session(_state: State<'_, WazAppState>) -> Result<bool, String> {
    // Check if there's a saved session in wazapp-core store
    // For now, return false to always show QR
    Ok(false)
}

#[tauri::command]
async fn wazapp_start_session(
    app: AppHandle,
    _state: State<'_, WazAppState>,
    device_name: String,
) -> Result<i32, String> {
    let app_handle = app.clone();
    
    let mut callbacks = SESSION_CALLBACKS.get().unwrap().lock().await;
    
    // Register this app handle for callbacks
    callbacks.insert(-1, app_handle.clone());
    
    let session_id = unsafe {
        wz_start(
            event_callback,
            std::ffi::CString::new(device_name).unwrap().as_ptr(),
        )
    };
    
    if session_id >= 0 {
        // Update the callback map with the real session ID
        let mut callbacks = SESSION_CALLBACKS.get().unwrap().lock().await;
        if let Some(app_handle) = callbacks.remove(&-1) {
            callbacks.insert(session_id, app_handle);
        }
        Ok(session_id)
    } else {
        Err(format!("Failed to start session: {}", session_id))
    }
}

#[tauri::command]
async fn wazapp_send_message(
    _state: State<'_, WazAppState>,
    session_id: i32,
    jid: String,
    text: String,
) -> Result<(), String> {
    let result = unsafe {
        wz_send(
            session_id,
            std::ffi::CString::new(jid).unwrap().as_ptr(),
            std::ffi::CString::new(text).unwrap().as_ptr(),
        )
    };
    
    if result == 0 {
        Ok(())
    } else {
        Err(format!("Failed to send message: {}", result))
    }
}

#[tauri::command]
async fn wazapp_stop_session(
    _state: State<'_, WazAppState>,
    session_id: i32,
) -> Result<(), String> {
    let mut callbacks = SESSION_CALLBACKS.get().unwrap().lock().await;
    callbacks.remove(&session_id);
    
    unsafe { wz_stop(session_id) };
    Ok(())
}

#[tauri::command]
async fn wazapp_shutdown(_state: State<'_, WazAppState>) -> Result<(), String> {
    let mut callbacks = SESSION_CALLBACKS.get().unwrap().lock().await;
    callbacks.clear();
    unsafe { wz_shutdown() };
    Ok(())
}

#[tauri::command]
fn wazapp_get_version() -> String {
    unsafe {
        std::ffi::CStr::from_ptr(wz_version())
            .to_string_lossy()
            .into_owned()
    }
}

extern "C" fn event_callback(event_type: u32, payload: *const libc::c_char) {
    let payload_str = if payload.is_null() {
        String::new()
    } else {
        unsafe { std::ffi::CStr::from_ptr(payload).to_string_lossy().into_owned() }
    };
    
    let event = match event_type {
        1 => WazAppEvent::QrCode { base64: payload_str },
        2 => WazAppEvent::Connected { session_id: 0 },
        3 => {
            let parts: Vec<&str> = payload_str.split('|').collect();
            if parts.len() >= 3 {
                WazAppEvent::Message {
                    session_id: 0,
                    jid: parts[0].to_string(),
                    text: parts[1].to_string(),
                    timestamp: parts[2].parse().unwrap_or(0),
                }
            } else {
                return;
            }
        },
        4 => WazAppEvent::Error { session_id: 0, error: payload_str },
        5 => WazAppEvent::Closed { session_id: 0 },
        _ => return,
    };
    
    // Emit to all registered app handles
    if let Some(callbacks) = SESSION_CALLBACKS.get() {
        let callbacks = callbacks.try_lock();
        if let Ok(callbacks) = callbacks {
            for app_handle in callbacks.values() {
                let _ = app_handle.emit("wazapp-event", event.clone());
            }
        }
    }
}

fn main() {
    // Parse command line arguments for profile
    let args: Vec<String> = env::args().collect();
    let mut profile = None;
    
    for i in 1..args.len() {
        if args[i] == "--profile" && i + 1 < args.len() {
            profile = Some(args[i + 1].clone());
            break;
        }
    }
    
    let profile_name = profile.clone().unwrap_or_else(|| "default".to_string());
    let profile_dir = get_profile_dir(profile.as_deref());
    
    // Ensure profile directory exists
    std::fs::create_dir_all(&profile_dir).ok();
    
    tauri::Builder::default()
        .plugin(tauri_plugin_fs::init())
        .plugin(tauri_plugin_dialog::init())
        .plugin(tauri_plugin_notification::init())
        .plugin(tauri_plugin_clipboard_manager::init())
        .plugin(tauri_plugin_shell::init())
        .plugin(tauri_plugin_window_state::Builder::new().build())
        .manage(WazAppState::new(profile_name))
        .invoke_handler(tauri::generate_handler![
            wazapp_init,
            wazapp_has_session,
            wazapp_start_session,
            wazapp_send_message,
            wazapp_stop_session,
            wazapp_shutdown,
            wazapp_get_version,
        ])
        .setup(move |app| {
            let app_handle = app.handle().clone();
            let profile_dir_clone = profile_dir.clone();
            
            // Initialize wazapp-core on startup
            tauri::async_runtime::spawn(async move {
                tokio::time::sleep(std::time::Duration::from_millis(100)).await;
                let _ = app_handle.emit("wazapp-ready", ());
            });
            
            // Create main window loading WhatsApp Web
            let window = WebviewWindowBuilder::new(
                app,
                "main",
                WebviewUrl::External("https://web.whatsapp.com/".parse().unwrap()),
            )
            .title("WazApp")
            .inner_size(1100.0, 780.0)
            .min_inner_size(800.0, 600.0)
            .center()
            .visible(true)
            .data_directory(profile_dir_clone)
            .build()?;
            
            // Inject QR detection script after page loads (with delay for initial load)
            let window_clone = window.clone();
            tauri::async_runtime::spawn(async move {
                tokio::time::sleep(Duration::from_millis(2000)).await;
                let _ = window_clone.eval(QR_DETECTION_SCRIPT);
                
                // Re-inject periodically in case of navigation
                let mut interval = tokio::time::interval(Duration::from_secs(10));
                loop {
                    interval.tick().await;
                    let _ = window_clone.eval(QR_DETECTION_SCRIPT);
                }
            });
            
            // Setup system tray
            let show = MenuItem::with_id(app, "show", "Abrir WazApp", true, None::<&str>)?;
            let hide = MenuItem::with_id(app, "hide", "Fechar para bandeja", true, None::<&str>)?;
            let quit = MenuItem::with_id(app, "quit", "Sair", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&show, &hide, &quit])?;
            
            let tray = TrayIconBuilder::with_id("main-tray")
                .menu(&menu)
                .show_menu_on_left_click(true)
                .on_menu_event(|app, event| match event.id.as_ref() {
                    "show" => {
                        if let Some(window) = app.get_webview_window("main") {
                            let _ = window.show();
                            let _ = window.set_focus();
                        }
                    }
                    "hide" => {
                        if let Some(window) = app.get_webview_window("main") {
                            let _ = window.hide();
                        }
                    }
                    "quit" => app.exit(0),
                    _ => {}
                })
                .build(app)?;
            
            // Listen for wazapp-core events to show notifications and update badge
            let tray_clone = tray.clone();
            let app_handle_for_events = app.handle().clone();
            let app_handle_for_events_clone = app_handle_for_events.clone();
            let _ = app_handle_for_events.listen("wazapp-event", move |event| {
                if let Ok(payload) = serde_json::from_str::<WazAppEvent>(event.payload()) {
                    match payload {
                        WazAppEvent::Message { jid, text, .. } => {
                            // Show system notification
                            let _ = app_handle_for_events_clone.notification()
                                .builder()
                                .title(&format!("Nova mensagem de {}", jid))
                                .body(&text)
                                .show();
                            
                            // Update tray badge (tooltip with unread count)
                            // Note: Full badge support requires platform-specific code
                            let _ = tray_clone.set_tooltip(Some(&format!("WazApp - Nova mensagem de {}", jid)));
                        }
                        WazAppEvent::Connected { .. } => {
                            let _ = tray_clone.set_tooltip(Some("WazApp - Conectado"));
                        }
                        WazAppEvent::Disconnected => {
                            let _ = tray_clone.set_tooltip(Some("WazApp - Desconectado"));
                        }
                        WazAppEvent::BadgeUpdate { count } => {
                            if count > 0 {
                                let _ = tray_clone.set_tooltip(Some(&format!("WazApp - {} não lidas", count)));
                            } else {
                                let _ = tray_clone.set_tooltip(Some("WazApp"));
                            }
                        }
                        _ => {}
                    }
                }
            });
            
            // Handle window close -> hide to tray (Issue #2 behavior)
            let window_clone4 = window.clone();
            window.on_window_event(move |event| {
                if let WindowEvent::CloseRequested { api, .. } = event {
                    api.prevent_close();
                    let _ = window_clone4.hide();
                }
            });
            
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}