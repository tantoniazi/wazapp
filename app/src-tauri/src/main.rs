// WazApp - Tauri 2 + wazapp-core integration
// Desktop WhatsApp Linked Device client with native Metro W10M UI

use std::collections::HashMap;
use std::env;
use std::path::PathBuf;
use std::sync::OnceLock;

use tauri::{
    AppHandle, Emitter, Listener, Manager, State, WebviewUrl, WebviewWindowBuilder,
    menu::{Menu, MenuItem},
    tray::TrayIconBuilder,
    WindowEvent,
};
use tauri_plugin_notification::{Notification, NotificationExt};
use serde::{Deserialize, Serialize};
use wazapp_core::{wz_init, wz_start, wz_resume_session, wz_send, wz_stop, wz_shutdown, wz_version, wz_has_session};

static SESSION_CALLBACKS: OnceLock<tokio::sync::Mutex<HashMap<i32, tauri::AppHandle>>> = OnceLock::new();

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
    // Check if there's a saved session in wazapp-core store (native SQLite)
    let result = unsafe { wazapp_core::wz_has_session(0) };
    Ok(result > 0)
}

#[tauri::command]
async fn wazapp_resume_session(
    app: AppHandle,
    _state: State<'_, WazAppState>,
    device_name: String,
) -> Result<i32, String> {
    let app_handle = app.clone();
    
    let mut callbacks = SESSION_CALLBACKS.get().unwrap().lock().await;
    
    // Register this app handle for callbacks
    callbacks.insert(-1, app_handle.clone());
    
    let session_id = unsafe {
        wazapp_core::wz_resume_session(
            event_callback,
            std::ffi::CString::new(device_name).unwrap().as_ptr(),
            1, // session ID 1 (first/default session)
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
        Err(format!("Failed to resume session: {}", session_id))
    }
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

extern "C" fn event_callback(event_type: u32, session_id: i32, payload: *const libc::c_char) {
    let payload_str = if payload.is_null() {
        String::new()
    } else {
        unsafe { std::ffi::CStr::from_ptr(payload).to_string_lossy().into_owned() }
    };
    
    let event = match event_type {
        1 => WazAppEvent::QrCode { base64: payload_str },
        2 => WazAppEvent::Connected { session_id },
        3 => {
            let parts: Vec<&str> = payload_str.split('|').collect();
            if parts.len() >= 3 {
                WazAppEvent::Message {
                    session_id,
                    jid: parts[0].to_string(),
                    text: parts[1].to_string(),
                    timestamp: parts[2].parse().unwrap_or(0),
                }
            } else {
                return;
            }
        },
        4 => WazAppEvent::Error { session_id, error: payload_str },
        5 => WazAppEvent::Closed { session_id },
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
            wazapp_resume_session,
            wazapp_start_session,
            wazapp_send_message,
            wazapp_stop_session,
            wazapp_shutdown,
            wazapp_get_version,
        ])
        .setup(move |app| {
            let app_handle = app.handle().clone();
            
            // Initialize wazapp-core on startup
            tauri::async_runtime::spawn(async move {
                tokio::time::sleep(std::time::Duration::from_millis(100)).await;
                let _ = app_handle.emit("wazapp-ready", ());
            });
            
            // Create main window with the native Metro W10M Vue UI (not WebView with WhatsApp Web)
            let window = WebviewWindowBuilder::new(
                app,
                "main",
                WebviewUrl::App("index.html".into()),
            )
            .title("WazApp")
            .inner_size(1100.0, 780.0)
            .min_inner_size(400.0, 600.0)
            .center()
            .visible(true)
            .build()?;
            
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
            
            // Handle window close -> hide to tray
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