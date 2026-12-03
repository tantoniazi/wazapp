# SDD — WazApp: Desktop — Notificações Nativas e Badge

> **Versão**: 1.0  
> **Data**: 2026-11-02  
> **Status**: Draft — Aguardando Aprovação  
> **Issue**: #3 — Desktop: notificações nativas e badge  
> **Labels**: `epic/desktop`, `fase-1`, `rust`

---

## 1. Visão Geral

| Item | Detalhe |
|------|---------|
| **Produto** | WazApp Desktop (Tauri 2 + Vue 3) |
| **Plataformas** | Linux (DBus), Windows (Toast), macOS (UserNotifications) |
| **Frontend** | Vue 3 + TypeScript (WebView carrega web.whatsapp.com) |
| **Backend** | Tauri 2 + Rust (comandos nativos) |
| **Arquitetura** | WebView → JS Injection → Tauri Event → Native Notification |

---

## 2. Arquitetura de Notificações

```
┌─────────────────────────────────────────────────────────────────┐
│                        WebView (WhatsApp Web)                   │
│  ┌─────────────────────────────────────────────────────────┐   │
│  │  JS Injection (content script)                          │   │
│  │  - Detecta contador de não lidas (badge)                │   │
│  │  - Detecta nova mensagem (DOM observer)                 │   │
│  │  - Emite evento Tauri: `wazapp-webview-event`           │   │
│  └─────────────────────────────────────────────────────────┘   │
└──────────────────────────────┬────────────────────────────────┘
                               │ emitEvent('wazapp-webview-event', {type, data})
                               ▼
┌─────────────────────────────────────────────────────────────────┐
│                      Tauri Backend (Rust)                       │
│  ┌─────────────────────────────────────────────────────────┐   │
│  │  Event Listener: `wazapp-webview-event`                 │   │
│  │  - Parse payload (type: 'badgeUpdate' | 'message')      │   │
│  │  - Chama comando nativo de notificação                   │   │
│  │  - Atualiza badge da bandeja (tray)                     │   │
│  └─────────────────────────────────────────────────────────┘   │
└──────────────────────────────┬────────────────────────────────┘
                               │
          ┌────────────────────┼────────────────────┐
          ▼                    ▼                    ▼
┌──────────────────┐ ┌──────────────────┐ ┌──────────────────┐
│    Linux         │ │    Windows       │ │    macOS         │
│  (DBus)          │ │  (Toast)         │ │  (UNUserNotif)   │
│                  │ │                  │ │                  │
│ org.freedesktop  │ │ Windows.UI.Notif │ │ UNUserNotifCenter│
│ .Notifications   │ │ Badge:           │ │ Badge:           │
│ Badge: AppIndicator│  Tile/Toast     │ │  ApplicationBadge│
└──────────────────┘ └──────────────────┘ └──────────────────┘
```

---

## 2. Injeção JavaScript (WebView → Tauri)

### 2.1 Script de Injeção (`QR_DETECTION_SCRIPT` expandido)

```rust
// src-tauri/src/main.rs
const WEBVIEW_INJECTION_SCRIPT: &str = r#"
(function() {
    'use strict';
    
    // ===== Helpers =====
    function emitEvent(type, data) {
        if (window.__TAURI_IPC__) {
            window.__TAURI_IPC__.postMessage({
                type: 'wazapp-webview-event',
                payload: { type, data }
            });
        }
    }
    
    // ===== Seletores WhatsApp Web (atualizados periodicamente) =====
    const SELECTORS = {
        // Badge de não lidas
        unreadBadge: [
            'span[data-testid="unread-count"]',
            'span._2H6nH',
            'span[aria-label*="unread"]',
            'span[aria-label*="não lida"]',
            'span[aria-label*="no leída"]'
        ],
        // Lista de conversas (indica conectado)
        chatList: [
            'div[data-testid="chat-list"]',
            'div[data-testid="conversation-list"]',
            'div._1Oe6M',
            'div[aria-label*="Chat list"]',
            'div[aria-label*="Lista de conversas"]'
        ],
        // QR Code
        qrCode: [
            'canvas[aria-label="Scan me!"]',
            'canvas[data-ref]',
            'div[data-testid="qr-canvas"] canvas',
            'div._19vo_ canvas',
            'canvas'
        ],
        // Nova mensagem (para detectar mensagens individuais)
        messageIn: [
            'div[data-testid="msg-container"]',
            'div.message-in',
            'div._27K43'
        ],
        // Texto da mensagem
        messageText: [
            'span[data-testid="msg-text"]',
            'span.selectable-text',
            'div._21Ahp'
        ]
    };
    
    // ===== Estado =====
    let lastUnreadCount = 0;
    let lastQR = null;
    let lastConnected = false;
    let messageObserver = null;
    
    // ===== Funções de Detecção =====
    function findUnreadCount() {
        for (const selector of SELECTORS.unreadBadge) {
            const badges = document.querySelectorAll(selector);
            let total = 0;
            for (const badge of badges) {
                const text = badge.textContent || badge.getAttribute('aria-label') || '';
                const match = text.match(/\d+/);
                if (match) total += parseInt(match[0], 10);
            }
            if (total > 0) return total;
        }
        return 0;
    }
    
    function isQRScreen() {
        for (const selector of SELECTORS.qrCode) {
            if (document.querySelector(selector)) return true;
        }
        return false;
    }
    
    function findQRCode() {
        for (const selector of SELECTORS.qrCode) {
            const elements = document.querySelectorAll(selector);
            for (const el of elements) {
                if (el.tagName === 'CANVAS') {
                    try {
                        const dataUrl = el.toDataURL('image/png');
                        if (dataUrl && dataUrl.length > 100) {
                            const base64 = dataUrl.split(',')[1];
                            if (base64 && base64.length > 100) return base64;
                        }
                    } catch (e) { /* cross-origin */ }
                } else if (el.tagName === 'IMG' && el.src.startsWith('data:image')) {
                    const base64 = el.src.split(',')[1];
                    if (base64 && base64.length > 100) return base64;
                }
            }
        }
        return null;
    }
    
    function isConnected() {
        for (const selector of SELECTORS.chatList) {
            if (document.querySelector(selector)) return true;
        }
        return false;
    }
    
    // ===== Loop Principal =====
    function checkState() {
        // QR Code
        if (isQRScreen()) {
            const qr = findQRCode();
            if (qr && qr !== lastQR) {
                lastQR = qr;
                emitEvent('qrCode', qr);
            }
        } else {
            lastQR = null;
        }
        
        // Conexão
        const connected = isConnected();
        if (connected !== lastConnected) {
            lastConnected = connected;
            emitEvent(connected ? 'connected' : 'disconnected', {});
        }
        
        // Badge de não lidas
        const unread = findUnreadCount();
        if (unread !== lastUnreadCount) {
            lastUnreadCount = unread;
            emitEvent('badgeUpdate', { count: unread });
        }
    }
    
    // ===== Observador de Mensagens Novas =====
    function setupMessageObserver() {
        if (messageObserver) messageObserver.disconnect();
        
        messageObserver = new MutationObserver(() => {
            // Verificar novas mensagens recebidas
            for (const selector of SELECTORS.messageIn) {
                const messages = document.querySelectorAll(selector);
                messages.forEach(msg => {
                    if (!msg.dataset.wazappProcessed) {
                        msg.dataset.wazappProcessed = 'true';
                        const textEl = msg.querySelector(SELECTORS.messageText.join(','));
                        if (textEl) {
                            emitEvent('message', {
                                text: textEl.textContent?.trim() || '',
                                timestamp: Date.now()
                            });
                        }
                    }
                });
            }
        });
        
        messageObserver.observe(document.body, {
            childList: true,
            subtree: true
        });
    }
    
    // ===== Inicialização =====
    checkState();
    setupMessageObserver();
    setInterval(checkState, 2000);
})();
"#;
```

---

## 3. Backend Tauri — Comandos de Notificação

### 3.1 Comando de Notificação Nativa

```rust
// src-tauri/src/notifications.rs
use tauri::{AppHandle, Manager};
use tauri_plugin_notification::{Notification, NotificationExt};

#[tauri::command]
async fn show_notification(
    app: AppHandle,
    title: String,
    body: String,
) -> Result<(), String> {
    let notification = app.notification()
        .builder()
        .title(&title)
        .body(&body)
        .show()
        .map_err(|e| format!("Notification failed: {}", e))?;
    Ok(())
}

#[tauri::command]
async fn update_tray_badge(
    app: AppHandle,
    count: i32,
) -> Result<(), String> {
    // Linux: AppIndicator
    #[cfg(target_os = "linux")]
    {
        if let Some(tray) = app.tray_by_id("main-tray") {
            let tooltip = if count > 0 {
                format!("WazApp - {} não lidas", count)
            } else {
                "WazApp".to_string()
            };
            tray.set_tooltip(Some(&tooltip)).ok();
        }
    }
    
    // Windows: Taskbar badge
    #[cfg(target_os = "windows")]
    {
        // Requer windows-rs crate
        // set_taskbar_badge(count).ok();
    }
    
    // macOS: Dock badge
    #[cfg(target_os = "macos")]
    {
        // Requer objc2-foundation
        // set_dock_badge(count).ok();
    }
    
    Ok(())
}
```

### 3.2 Listener de Eventos WebView

```rust
// src-tauri/src/main.rs (dentro de .setup())
let _ = app_handle.listen("wazapp-webview-event", move |event| {
    if let Ok(payload) = serde_json::from_str::<WebviewEventPayload>(event.payload()) {
        let app_handle = app_handle.clone();
        
        match payload.event_type.as_str() {
            "message" => {
                // Notificação de nova mensagem
                let _ = app_handle.notification()
                    .builder()
                    .title(&format!("Nova mensagem de {}", payload.data.jid.unwrap_or("WhatsApp")))
                    .body(&payload.data.text.unwrap_or("Nova mensagem"))
                    .show();
                
                // Atualiza badge
                let _ = update_tray_badge(app_handle, payload.data.unread_count.unwrap_or(1));
            }
            "badgeUpdate" => {
                let _ = update_tray_badge(app_handle, payload.data.count);
            }
            "connected" => {
                if let Some(tray) = app_handle.tray_by_id("main-tray") {
                    tray.set_tooltip(Some("WazApp - Conectado")).ok();
                }
            }
            "disconnected" => {
                if let Some(tray) = app_handle.tray_by_id("main-tray") {
                    tray.set_tooltip(Some("WazApp - Desconectado")).ok();
                }
            }
            "qrCode" => {
                // QR code já tratado no frontend Vue
            }
            _ => {}
        }
    }
});

#[derive(Deserialize)]
struct WebviewEventPayload {
    #[serde(rename = "type")]
    event_type: String,
    data: WebviewEventData,
}

#[derive(Deserialize)]
struct WebviewEventData {
    jid: Option<String>,
    text: Option<String>,
    timestamp: Option<i64>,
    count: Option<i32>,
    unread_count: Option<i32>,
}
```

---

## 4. Bandeja do Sistema (Tray) com Badge

### 4.1 Setup da Bandeja

```rust
// src-tauri/src/main.rs
use tauri::{
    menu::{Menu, MenuItem},
    tray::TrayIconBuilder,
};

// Dentro de .setup()
let show = MenuItem::with_id(app, "show", "Abrir WazApp", true, None::<&str>)?;
let hide = MenuItem::with_id(app, "hide", "Fechar para bandeja", true, None::<&str>)?;
let quit = MenuItem::with_id(app, "quit", "Sair", true, None::<&str>)?;
let menu = Menu::with_items(app, &[&show, &hide, &quit])?;

let tray = TrayIconBuilder::with_id("main-tray")
    .menu(&menu)
    .show_menu_on_left_click(true)
    .icon(app.default_window_icon().unwrap().clone())
    .on_tray_icon_event(|tray, event| {
        if let tauri::tray::TrayIconEvent::Click { button: tauri::tray::MouseButton::Left, .. } = event {
            if let Some(window) = tray.app_handle().get_webview_window("main") {
                let _ = window.show();
                let _ = window.set_focus();
            }
        }
    })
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
```

---

## 5. Linux — DBus Notifications (Detalhado)

### 5.1 Implementação via `dbus` crate

```rust
// src-tauri/src/notifications_linux.rs
#[cfg(target_os = "linux")]
use dbus::blocking::{Connection, Proxy};
use dbus::arg::{Variant, Arg};
use std::time::Duration;

#[cfg(target_os = "linux")]
pub fn send_dbus_notification(
    app_name: &str,
    summary: &str,
    body: &str,
    icon: Option<&str>,
    urgency: u8, // 0=low, 1=normal, 2=critical
    timeout_ms: i32,
) -> Result<(), Box<dyn std::error::Error>> {
    let conn = Connection::new_session()?;
    
    let proxy = Proxy::new(
        "org.freedesktop.Notifications",
        "/org/freedesktop/Notifications",
        Duration::from_secs(5),
        &conn,
    );
    
    let actions: Vec<(String, String)> = vec![];
    let hints = std::collections::HashMap::new();
    let timeout = timeout_ms;
    
    let id: u32 = proxy.method_call(
        "org.freedesktop.Notifications",
        "Notify",
        (
            app_name,
            0u32,           // replaces_id
            icon.unwrap_or(""), // app_icon
            summary,
            body,
            actions,        // actions
            hints,          // hints
            timeout,        // expire_timeout
        ),
    )?;
    
    Ok(())
}
```

---

## 6. Windows — Toast Notifications

```rust
// src-tauri/src/notifications_windows.rs
#[cfg(target_os = "windows")]
use windows::UI::Notifications::{ToastNotificationManager, ToastTemplateType, ToastNotification};
use windows::Data::Xml::Dom::XmlDocument;

#[cfg(target_os = "windows")]
pub fn send_windows_toast(title: &str, body: &str) -> Result<(), Box<dyn std::error::Error>> {
    use windows::core::HSTRING;
    
    let manager = ToastNotificationManager::GetDefault()?;
    let template = ToastTemplateType::ToastText02;
    let xml = manager.GetTemplateContent(template)?;
    
    let text_elements = xml.GetElementsByTagName(&HSTRING::from("text"))?;
    text_elements.Item(0)?.SetInnerText(&HSTRING::from(title))?;
    text_elements.Item(1)?.SetInnerText(&HSTRING::from(body))?;
    
    let toast = ToastNotification::CreateToastNotification(&xml)?;
    manager.CreateToastNotifier()?.Show(&toast)?;
    
    Ok(())
}
```

---

## 7. macOS — UserNotifications

```rust
// src-tauri/src/notifications_macos.rs
#[cfg(target_os = "macos")]
use objc2_foundation::{NSString, NSNumber};
use objc2_app_kit::NSUserNotificationCenter;

#[cfg(target_os = "macos")]
pub fn send_macos_notification(title: &str, body: &str) -> Result<(), Box<dyn std::error::Error>> {
    let center = NSUserNotificationCenter::defaultUserNotificationCenter();
    
    let notification = objc2_app_kit::NSUserNotification::new();
    notification.setTitle(&NSString::from_str(title));
    notification.setInformativeText(&NSString::from_str(body));
    notification.setSoundName(None);
    
    center.deliverNotification(&notification);
    Ok(())
}
```

---

## 8. Integração no Tauri Principal

```rust
// src-tauri/src/main.rs
mod notifications;
#[cfg(target_os = "linux")]
mod notifications_linux;
#[cfg(target_os = "windows")]
mod notifications_windows;
#[cfg(target_os = "macos")]
mod notifications_macos;

use notifications::{show_notification, update_tray_badge};

fn main() {
    tauri::Builder::default()
        .plugin(tauri_plugin_notification::init()) // Base plugin
        .invoke_handler(tauri::generate_handler![
            show_notification,
            update_tray_badge,
            // ... outros comandos
        ])
        .setup(|app| {
            // ... setup tray, webview, injection script
            // Injeção do script no WebView
            let window = WebviewWindowBuilder::new(...).build()?;
            
            let window_clone = window.clone();
            tauri::async_runtime::spawn(async move {
                tokio::time::sleep(Duration::from_millis(2000)).await;
                let _ = window_clone.eval(WEBVIEW_INJECTION_SCRIPT);
                
                let mut interval = tokio::time::interval(Duration::from_secs(10));
                loop {
                    interval.tick().await;
                    let _ = window_clone.eval(WEBVIEW_INJECTION_SCRIPT);
                }
            });
            
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error");
}
```

---

## 8. Cargo.toml — Dependências

```toml
[dependencies]
tauri = { version = "2", features = ["notification", "tray-icon", "fs", "shell", "window-state"] }
tauri-plugin-notification = "2"
tauri-plugin-fs = "2"
tauri-plugin-dialog = "2"
tauri-plugin-clipboard-manager = "2"
tauri-plugin-shell = "2"
tauri-plugin-window-state = "2"

# Linux DBus
dbus = { version = "0.10", features = ["blocking"], target = "cfg(target_os = 'linux')" }

# Windows
windows = { version = "0.58", features = [
    "UI_Notifications",
    "Data_Xml_Dom",
    "Win32_Foundation",
    "Win32_UI_Shell",
], target = "cfg(target_os = 'windows')" }

# macOS
obj = { version = "0.1", target = "cfg(target_os = 'macos')" }
objc2-foundation = { version = "0.6", target = "cfg(target_os = 'macos')" }
objc2-app-kit = { version = "0.6", target = "cfg(target_os = 'macos')" }

# Serialization
serde = { version = "1", features = ["derive"] }
serde_json = "1"
```

---

## 9. Critérios de Aceite (Issue #3)

| Critério | Como Verificar |
|----------|----------------|
| **Linux DBus** | `notify-send` funciona; notificação aparece no centro de notificações GNOME/KDE |
| **Windows Toast** | Notificação aparece no Action Center / Toast popup |
| **macOS** | Notificação aparece no Notification Center |
| **Badge Tray** | Ícone da bandeja mostra contador (Linux: AppIndicator; Windows: Taskbar; macOS: Dock badge) |
| **Detecção WebView** | JS injection detecta contador + nova mensagem → emite evento Tauri |

---

## 9. Testes

```bash
# Linux
cargo test --target x86_64-unknown-linux-gnu notification_linux

# Windows (via cross)
cross test --target x86_64-pc-windows-msvc notification_windows

# macOS
cargo test --target x86_64-apple-darwin notification_macos

# Integração completa
cargo tauri build
./target/release/wazapp
# 1. Abrir WhatsApp Web no WebView
# 2. Simular mensagem recebida (via JS console)
# 3. Verificar notificação nativa + badge tray
```

---

## 10. Entregáveis

| Artefato | Local |
|----------|-------|
| JS Injection Script | `src-tauri/src/main.rs` (const `WEBVIEW_INJECTION_SCRIPT`) |
| Notification Commands | `src-tauri/src/notifications.rs` |
| Linux DBus | `src-tauri/src/notifications_linux.rs` |
| Windows Toast | `src-tauri/src/notifications_windows.rs` |
| macOS UNUserNotification | `src-tauri/src/notifications_macos.rs` |
| Tray + Badge | `src-tauri/src/main.rs` (TrayIconBuilder) |
| CI/CD | `.github/workflows/desktop.yml` (matrix build Linux/Windows/macOS) |
