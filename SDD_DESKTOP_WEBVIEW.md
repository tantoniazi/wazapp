# SDD — WazApp: Desktop — WebView com WhatsApp Web (QR Login)

> **Versão**: 1.0  
> **Data**: 2026-11-02  
> **Status**: Draft — Aguardando Aprovação  
> **Issue**: #1 — Desktop: janela WebView com WhatsApp Web (QR login)  
> **Labels**: `epic/desktop`, `fase-1`, `rust`

---

## 1. Visão Geral

| Item | Detalhe |
|------|---------|
| **Produto** | WazApp Desktop — Cliente WhatsApp via WebView |
| **Framework** | Tauri 2 (Rust + WebView) |
| **Frontend** | web.whatsapp.com (carregado no WebView) |
| **Autenticação** | QR Code (Linked Device) |
| **Plataformas** | Linux x86_64 (CI), Windows, macOS |
| **Perfil** | Isolamento de dados via `data_directory` |

---

## 2. Arquitetura

```
┌─────────────────────────────────────────────────────────────────┐
│                        WazApp Desktop                           │
│  ┌─────────────────────────────────────────────────────────┐   │
│  │  Tauri 2 WebView (web.whatsapp.com)                     │   │
│  │  - QR Login (Linked Device)                             │   │
│  │  - Persistência de sessão (cookies, localStorage)       │   │
│  └─────────────────────────────────────────────────────────┘   │
│                              │                                  │
│                    Tauri Commands / Events                      │
│                              ▼                                  │
│  ┌─────────────────────────────────────────────────────────┐   │
│  │  Rust Backend (Tauri)                                   │   │
│  │  - Window management                                    │   │
│  │  - Profile isolation (data_directory)                   │   │
│  │  - Tray / Notifications (futuro)                        │   │
│  └─────────────────────────────────────────────────────────┘   │
└─────────────────────────────────────────────────────────────────┘
```

---

## 3. Implementação Tauri

### 3.1 Cargo.toml (app/src-tauri)

```toml
[package]
name = "wazapp"
version = "0.1.0"
edition = "2021"

[build-dependencies]
tauri-build = { version = "2", features = [] }

[dependencies]
tauri = { version = "2", features = [
    "tray-icon",
    "window-state",
    "fs",
    "dialog",
    "notification",
    "shell",
    "clipboard-manager",
] }
tauri-plugin-window-state = "2"
tauri-plugin-fs = "2"
tauri-plugin-dialog = "2"
tauri-plugin-notification = "2"
tauri-plugin-clipboard-manager = "2"
tauri-plugin-shell = "2"

serde = { version = "1", features = ["derive"] }
serde_json = "1"
dirs = "5"
```

### 3.2 Main.rs — Janela Principal

```rust
// src-tauri/src/main.rs
use std::env;
use std::path::PathBuf;
use tauri::{
    AppHandle, Manager, WebviewUrl, WebviewWindowBuilder,
    menu::{Menu, MenuItem},
    tray::TrayIconBuilder,
    WindowEvent,
};

fn get_profile_dir(profile: Option<&str>) -> PathBuf {
    let base = dirs::data_local_dir().unwrap_or_else(|| PathBuf::from("/tmp"));
    let profile_name = profile.unwrap_or("default");
    base.join("wazapp").join("profiles").join(profile_name)
}

struct WazAppState {
    profile: String,
}

impl WazAppState {
    fn new(profile: String) -> Self {
        Self { profile }
    }
}

fn main() {
    // Parse CLI args for profile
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
            // comandos futuros
        ])
        .setup(move |app| {
            let app_handle = app.handle().clone();
            let profile_dir_clone = profile_dir.clone();
            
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
            .data_directory(profile_dir_clone)  // Profile isolation
            .build()?;
            
            // Setup system tray (básico)
            let show = MenuItem::with_id(app, "show", "Abrir WazApp", true, None::<&str>)?;
            let hide = MenuItem::with_id(app, "hide", "Fechar para bandeja", true, None::<&str>)?;
            let quit = MenuItem::with_id(app, "quit", "Sair", true, None::<&str>)?;
            let menu = Menu::with_items(app, &[&show, &hide, &quit])?;
            
            TrayIconBuilder::with_id("main-tray")
                .menu(&menu)
                .show_menu_on_left_click(true)
                .icon(app.default_window_icon().unwrap().clone())
                .on_tray_icon_event(|tray, event| {
                    if let tauri::tray::TrayIconEvent::Click { 
                        button: tauri::tray::MouseButton::Left, 
                        .. 
                    } = event 
                    {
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
            
            // Handle window close -> hide to tray
            let window_clone = window.clone();
            window.on_window_event(move |event| {
                if let WindowEvent::CloseRequested { api, .. } = event {
                    api.prevent_close();
                    let _ = window_clone.hide();
                }
            });
            
            Ok(())
        })
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
```

### 3.2 tauri.conf.json

```json
{
  "$schema": "https://schema.tauri.app/config/2",
  "productName": "WazApp",
  "version": "0.1.0",
  "identifier": "com.tantoniazi.wazapp",
  "build": {
    "beforeDevCommand": "npm run dev",
    "beforeBuildCommand": "npm run build",
    "devUrl": "http://localhost:1420",
    "frontendDist": "../dist"
  },
  "app": {
    "security": {
      "csp": "default-src 'self' https://web.whatsapp.com https://*.whatsapp.net https://*.whatsapp.com wss://web.whatsapp.com wss://*.whatsapp.net wss://*.whatsapp.com data: blob: 'unsafe-inline' 'unsafe-eval'; connect-src 'self' https://web.whatsapp.com https://*.whatsapp.net https://*.whatsapp.com wss://web.whatsapp.com wss://*.whatsapp.net wss://*.whatsapp.com; img-src 'self' https://web.whatsapp.com https://*.whatsapp.net https://*.whatsapp.com data: blob:; media-src 'self' https://web.whatsapp.com https://*.whatsapp.net https://*.whatsapp.com data: blob:; script-src 'self' 'unsafe-inline' 'unsafe-eval'; style-src 'self' 'unsafe-inline'; frame-ancestors 'none'; base-uri 'self'; form-action 'self';"
    },
    "trayIcon": {
      "iconPath": "icons/icon.png"
    }
  },
  "bundle": {
    "active": true,
    "targets": "all",
    "icon": [
      "icons/32x32.png",
      "icons/128x128.png",
      "icons/128x128@2x.png",
      "icons/icon.icns",
      "icons/icon.ico"
    ],
    "linux": {
      "deb": {
        "depends": ["libgtk-3-0", "libwebkit2gtk-4.1-0", "libayatana-appindicator3-1", "librsvg2-common"],
        "section": "network"
      },
      "appimage": {
        "bundleMediaFramework": true
      }
    }
  },
  "plugins": {}
}
```

---

## 4. Frontend Vue (Mínimo)

### 4.1 App.vue (Placeholder)

```vue
<!-- app/src/App.vue -->
<template>
  <div class="app">
    <div class="loading-screen">
      <div class="loading-content">
        <div class="logo">
          <svg width="64" height="64" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2">
            <path d="M21 15a2 2 0 0 1-2 2H7l-4 4V5a2 2 0 0 1 2-2h14a2 2 0 0 1 2 2z"></path>
          </svg>
        </div>
        <h1>WazApp</h1>
        <p>Carregando WhatsApp Web...</p>
        <div class="spinner"></div>
      </div>
    </div>
  </div>
</template>

<script setup lang="ts">
import { onMounted } from 'vue';

// Minimal frontend - WhatsApp Web loads in the Tauri WebView directly
// This page is only shown briefly during startup

onMounted(() => {
  console.log('[WazApp] Frontend mounted - WebView loads WhatsApp Web externally');
});
</script>

<style scoped>
* { margin: 0; padding: 0; box-sizing: border-box; }
html, body, #app { width: 100%; height: 100%; background: #000; color: #fff; font-family: system-ui, sans-serif; }
.loading-screen { display: flex; align-items: center; justify-content: center; width: 100%; height: 100%; }
.loading-content { text-align: center; padding: 24px; }
.logo { color: #0066FF; margin-bottom: 24px; }
.loading-content h1 { font-size: 42px; font-weight: 300; margin-bottom: 8px; }
.loading-content p { color: #ccc; margin-bottom: 24px; }
.spinner { width: 40px; height: 40px; border: 3px solid #333; border-top-color: #0066FF; border-radius: 50%; animation: spin 1s linear infinite; margin: 0 auto; }
@keyframes spin { to { transform: rotate(360deg); } }
</style>
```

---

## 5. CI/CD — GitHub Actions

```yaml
# .github/workflows/desktop.yml
name: Desktop Build

on:
  push:
    branches: [main, develop]
  pull_request:
    branches: [main]

jobs:
  build-linux:
    name: Build Linux x86_64
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      
      - name: Setup Rust
        uses: dtolnay/rust-toolchain@stable
        with:
          target: x86_64-unknown-linux-gnu
      
      - name: Install system deps
        run: |
          sudo apt update && sudo apt install -y \
            libgtk-3-dev libwebkit2gtk-4.1-dev \
            libayatana-appindicator3-dev librsvg2-dev \
            libssl-dev pkg-config
      
      - name: Setup Node
        uses: actions/setup-node@v4
        with:
          node-version: '20'
          cache: 'npm'
          cache-dependency-path: app/package-lock.json
      
      - name: Cache cargo
        uses: Swatinem/rust-cache@v2
      
      - name: Install frontend deps
        run: cd app && npm ci
      
      - name: Build frontend
        run: cd app && npm run build
      
      - name: Build Tauri app
        run: |
          cd app/src-tauri
          cargo tauri build --release
      
      - name: Upload artifact
        uses: actions/upload-artifact@v4
        with:
          name: wazapp-linux-x64
          path: |
            app/src-tauri/target/release/bundle/deb/*.deb
            app/src-tauri/target/release/bundle/appimage/*.AppImage
```

---

## 6. Critérios de Aceite (Issue #1)

| Critério | Como Verificar |
|----------|----------------|
| **`cargo check` verde** | `cd app/src-tauri && cargo check` — sem erros |
| **Janela 1100×780** | Janela abre com dimensões corretas, redimensionável, título "WazApp" |
| **WhatsApp Web + QR** | WebView carrega `web.whatsapp.com`, QR code aparece para scan |
| **Sessão persiste** | Fechar/reabrir app → WhatsApp Web mantém login (cookies no `data_directory`) |
| **CI Linux x86_64** | GitHub Actions `desktop.yml` → build Linux x86_64 verde |

---

## 7. Testes Locais

```bash
# 1. Build frontend
cd app && npm run build

# 2. Build Tauri (debug)
cd app/src-tauri && cargo tauri dev

# 3. Build Tauri (release)
cd app/src-tauri && cargo tauri build --release

# 4. Testar executável
./app/src-tauri/target/release/wazapp
# 1. Janela abre 1100x780
# 2. Título "WazApp"
# 3. WhatsApp Web carrega
# 4. QR code aparece
# 4. Scan QR → conecta
# 5. Fechar → esconde para tray
# 6. Reabrir → sessão mantida
```

---

## 8. Entregáveis

| Artefato | Local |
|----------|-------|
| `main.rs` | `app/src-tauri/src/main.rs` |
| `tauri.conf.json` | `app/src-tauri/tauri.conf.json` |
| `Cargo.toml` | `app/src-tauri/Cargo.toml` |
| `App.vue` | `app/src/App.vue` |
| `package.json` | `app/package.json` |
| CI Pipeline | `.github/workflows/desktop.yml` |
| Ícones | `app/src-tauri/icons/` |
