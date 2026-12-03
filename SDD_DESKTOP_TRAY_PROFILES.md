# SDD — WazApp: Desktop — Bandeja (Tray), Fechar para Bandeja e Perfis

> **Versão**: 1.0  
> **Data**: 2026-11-02  
> **Status**: Draft — Aguardando Aprovação  
> **Issue**: #2 — Desktop: bandeja (tray), fechar para bandeja e perfis  
> **Labels**: `epic/desktop`, `fase-1`, `rust`

---

## 1. Visão Geral

| Item | Detalhe |
|------|---------|
| **Produto** | WazApp Desktop (Tauri 2 + Vue 3) |
| **Comportamento** | App desktop real (estilo ZapZap/Franz) |
| **Plataformas** | Linux, Windows, macOS |
| **Perfis** | Isolamento de dados do WebView por conta |

---

## 2. Comportamento da Bandeja (Tray)

### 2.1 Estados da Janela

```
┌─────────────────────────────────────────────────────────────────┐
│                        Estados da Janela                        │
│                                                                 │
│   [Aberta] ◄──────────────────────────────────► [Oculta/Bandeja]│
│      │                                    │                     │
│      │ User clica "X" (close)             │ User clica ícone    │
│      │ (se configurado)                   │ (left click)        │
│      ▼                                    ▼                     │
│   [Oculta] ─────────────────────────────► [Restaurada]         │
│                                                                 │
│   Menu Bandeja: [Abrir] [Fechar] [Sair]                        │
└─────────────────────────────────────────────────────────────────┘
```

### 2.2 Comportamento do "X" (Fechar)

| Configuração | Comportamento |
|--------------|---------------|
| `close_to_tray = true` (padrão) | `X` → esconde janela, mantém processo, ícone na bandeja |
| `close_to_tray = false` | `X` → `app.exit(0)` (encerra processo) |

---

## 3. Implementação Tauri

### 3.1 Configuração de Perfil (CLI)

```rust
// src-tauri/src/main.rs
use std::env;
use std::path::PathBuf;
use std::sync::OnceLock;

// ===== Profile Management =====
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
        // ... rest of setup
}
```

### 3.2 WebView com Diretório de Dados Isolado

```rust
// Inside .setup()
let profile_dir_clone = profile_dir.clone();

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
.data_directory(profile_dir_clone)  // <-- ISOLAMENTO DE PERFIL AQUI
.build()?;
```

### 3.3 Bandeja (Tray) com Menu

```rust
use tauri::{
    menu::{Menu, MenuItem},
    tray::TrayIconBuilder,
    WindowEvent,
};

// Inside .setup() after window creation
let show = MenuItem::with_id(app, "show", "Abrir WazApp", true, None::<&str>)?;
let hide = MenuItem::with_id(app, "hide", "Fechar para bandeja", true, None::<&str>)?;
let quit = MenuItem::with_id(app, "quit", "Sair", true, None::<&str>)?;
let menu = Menu::with_items(app, &[&show, &hide, &quit])?;

let tray = TrayIconBuilder::with_id("main-tray")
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
```

### 3.4 Fechar Janela → Esconder para Bandeja

```rust
// Inside .setup() after window creation
let window_clone = window.clone();
window.on_window_event(move |event| {
    if let WindowEvent::CloseRequested { api, .. } = event {
        // Verificar configuração (pode vir de settings depois)
        let close_to_tray = true; // TODO: ler de config
        
        if close_to_tray {
            api.prevent_close();
            let _ = window_clone.hide();
        }
    }
});
```

### 3.5 Persistência de Configuração (close_to_tray)

```rust
// src-tauri/src/config.rs
use serde::{Deserialize, Serialize};
use std::fs;
use std::path::PathBuf;

#[derive(Debug, Serialize, Deserialize, Default)]
pub struct AppConfig {
    pub close_to_tray: bool,
    pub start_minimized: bool,
    pub auto_start: bool,
}

impl AppConfig {
    pub fn load() -> Self {
        let config_path = Self::config_path();
        if config_path.exists() {
            let content = fs::read_to_string(&config_path).unwrap_or_default();
            serde_json::from_str(&content).unwrap_or_default()
        } else {
            Self::default()
        }
    }
    
    pub fn save(&self) -> Result<(), Box<dyn std::error::Error>> {
        let config_path = Self::config_path();
        if let Some(parent) = config_path.parent() {
            fs::create_dir_all(parent)?;
        }
        let content = serde_json::to_string_pretty(self)?;
        fs::write(config_path, content)?;
        Ok(())
    }
    
    fn config_path() -> PathBuf {
        dirs::config_dir()
            .unwrap_or_else(|| PathBuf::from("."))
            .join("wazapp")
            .join("config.json")
    }
}
```

### 3.6 Comando Tauri para Toggle close_to_tray

```rust
// src-tauri/src/config_commands.rs
use tauri::{AppHandle, State};

#[tauri::command]
fn get_config(state: State<'_, AppConfig>) -> AppConfig {
    state.0.lock().unwrap().clone()
}

#[tauri::command]
fn set_close_to_tray(app: AppHandle, value: bool, state: State<'_, AppConfig>) -> Result<(), String> {
    let mut config = state.0.lock().unwrap();
    config.close_to_tray = value;
    config.save().map_err(|e| e.to_string())?;
    Ok(())
}
```

---

## 4. Isolamento de Perfil (Profile Isolation)

### 4.1 Estrutura de Diretórios

```
~/.local/share/wazapp/
├── profiles/
│   ├── default/
│   │   ├── cookies
│   │   ├── localStorage/
│   │   ├── IndexedDB/
│   │   ├── ServiceWorker/
│   │   ├── Cache/
│   │   └── ...
│   ├── trabalho/
│   │   ├── cookies
│   │   └── ...
│   └── pessoal/
│       ├── cookies
│       └── ...
└── config.json
```

### 4.2 Uso via CLI

```bash
# Perfil padrão
wazapp

# Perfil "trabalho"
wazapp --profile trabalho

# Perfil "pessoal"
wazapp --profile pessoal
```

### 4.3 Menu de Perfil no Tray (Futuro)

```rust
// Adicionar ao menu da bandeja
let profiles_menu = Menu::with_items(app, &[
    &MenuItem::with_id(app, "profile-default", "Perfil: Padrão", true, None::<&str>)?,
    &MenuItem::with_id(app, "profile-work", "Perfil: Trabalho", true, None::<&str>)?,
    &MenuItem::with_id(app, "profile-personal", "Perfil: Pessoal", true, None::<&str>)?,
    &MenuItem::with_id(app, "profile-new", "Novo Perfil...", true, None::<&str>)?,
])?;

let menu = Menu::with_items(app, &[
    &show, &hide, &quit,
    &MenuItem::with_id(app, "profiles", "Perfis", true, Some(profiles_menu))?,
])?;
```

---

## 5. Integração com Window State

```rust
// Tauri plugin para persistir estado da janela
tauri_plugin_window_state::Builder::new()
    .with_state_flags(tauri_plugin_window_state::StateFlags::all())
    .build()
```

Isso salva/restaura automaticamente:
- Posição da janela
- Tamanho da janela
- Estado maximizado/minimizado
- Por perfil (via `data_directory`)

---

## 6. Cargo.toml — Dependências

```toml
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

dirs = "5"
serde = { version = "1", features = ["derive"] }
serde_json = "1"
```

---

## 7. Critérios de Aceite (Issue #2)

| Critério | Como Verificar |
|----------|----------------|
| **Ícone na bandeja com menu** | Clique direito no ícone → menu [Abrir] [Fechar] [Sair] |
| **Fechar esconde para bandeja** | Clicar "X" → janela some, processo continua, ícone na bandeja |
| **Clique no ícone restaura** | Left-click no ícone da bandeja → janela aparece focada |
| **Perfis isolados** | `wazapp --profile trabalho` → dados separados de `default` |
| **CLI --profile** | `wazapp --profile trabalho` → abre com perfil "trabalho" |

---

## 8. Testes

```bash
# Build
cargo tauri build

# Testar perfil default
./target/release/wazapp
# 1. Verificar ícone na bandeja
# 2. Clicar "X" → janela esconde
# 3. Left-click no tray → restaura
# 4. Menu tray → "Sair" → processo encerra

# Testar perfil trabalho
./target/release/wazapp --profile trabalho
# Verificar dados isolados em ~/.local/share/wazapp/profiles/trabalho/

# Testar config close_to_tray
# Editar ~/.config/wazapp/config.json → "close_to_tray": false
# Reiniciar → "X" deve encerrar processo
```

---

## 8. Entregáveis

| Artefato | Local |
|----------|-------|
| Profile Management | `src-tauri/src/main.rs` (get_profile_dir, CLI parsing) |
| Tray + Menu | `src-tauri/src/main.rs` (TrayIconBuilder) |
| Close to Tray | `src-tauri/src/main.rs` (WindowEvent::CloseRequested) |
| Profile Isolation | `WebviewUrl::External(...).data_directory(profile_dir)` |
| Config Persistence | `src-tauri/src/config.rs` (AppConfig) |
| Config Commands | `src-tauri/src/config_commands.rs` |
| CLI Args | `src-tauri/src/main.rs` (env::args parsing) |
