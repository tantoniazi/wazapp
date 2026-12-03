# SDD — WazApp: Cliente WhatsApp para Plataformas MeeGo (N9 Harmattan + N900 Fremantle)

> **Versão**: 1.0  
> **Data**: 2026-11-02  
> **Status**: Draft — Consolidado  
> **Referências**: Issue #4 (Core), #5 (FFI), #6 (Harmattan QML), #7 (Fremantle Port)

---

## 1. Visão Geral Consolidada

| Aspecto | **Harmattan (Nokia N9)** | **Fremantle (Nokia N900)** |
|---------|--------------------------|----------------------------|
| **Plataforma** | MeeGo 1.2 Harmattan | Maemo 5 Fremantle |
| **Device** | Nokia N9 | Nokia N900 |
| **CPU** | ARMv7 (OMAP3630) | ARMv6 (OMAP3430) / ARMv7 |
| **RAM** | 256-512 MB | 256 MB (compartilhada) |
| **Qt** | **4.7.4** | **4.6.2** |
| **QtQuick** | **1.1** | **1.0** |
| **Libc** | glibc 2.11 | **musl** (ou eglibc legacy) |
| **Componentes QML** | `com.nokia.meego 1.0` | `com.nokia.maemo 1.0` |
| **Tema** | MeeGo Touch | **Hildon / GTK-Qt** |
| **Packaging** | .deb (armel) | **.deb (armel) + Aegis** |
| **Notificações** | MeeGo Notifications | libnotify / hildon-banner |

### Arquitetura Comum (wazapp-core)

```
┌─────────────────────────────────────────────────────────────────┐
│                      wazapp-core (Rust)                         │
│  ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐          │
│  │  Crypto  │ │ Protocol │ │ Session  │ │  Store   │          │
│  │ Ed25519  │ │  Noise   │ │ Lifecycle│ │ SQLite   │          │
│  │ X25519   │ │  XX      │ │  State   │ │  (WAL)   │          │
│  │ HKDF     │ │ Protobuf │ │ Events   │ │ Sessions │          │
│  └──────────┘ └──────────┘ └──────────┘ └──────────┘          │
│         ▲              ▲              ▲              ▲         │
│         │ C FFI        │              │              │         │
│         ▼              ▼              ▼              ▼         │
└─────────│──────────────│──────────────│──────────────│─────────┘
          │              │              │              │
    ┌─────┴─────┐  ┌─────┴─────┐  ┌─────┴─────┐  ┌─────┴─────┐
    │ Harmattan │  │ Fremantle │  │  Desktop  │  │  Tests    │
    │  (N9)     │  │  (N900)   │  │  (Tauri)  │  │  (C API)  │
    └───────────┘  └───────────┘  └───────────┘  └───────────┘
```

---

## 2. wazapp-core — Núcleo Compartilhado (Rust)

### 2.1 Módulos Principais

| Módulo | Responsabilidade | Arquivo |
|--------|------------------|---------|
| **crypto** | Ed25519, X25519, HKDF, AES-GCM | `crypto/mod.rs` |
| **protocol** | WebSocket, Noise XX, Protobuf | `protocol/mod.rs` |
| **handshake** | Noise XX handshake (init/resume) | `protocol/handshake.rs` |
| **session** | Lifecycle, event loop, FFI callbacks | `session/mod.rs` |
| **store** | SQLite WAL (sessions, keys, msgs) | `store/mod.rs` |
| **ffi** | C ABI exports (`wz_*`) | `ffi/mod.rs` |
| **proto** | Protobuf generated (`whatsapp.rs`) | `proto/mod.rs` |

### 2.2 FFI C ABI (`include/wazapp_core.h`)

```c
// Eventos
typedef enum { WZ_EVENT_QR_CODE=1, WZ_EVENT_CONNECTED=2, WZ_EVENT_MESSAGE=3, WZ_EVENT_ERROR=4, WZ_EVENT_CLOSED=5 } wz_event_type_t;
typedef void (*wz_event_callback_t)(uint32_t event_type, const char* payload);

// Core
int wz_init(void);
int wz_start(wz_event_callback_t callback, const char* device_name);
int wz_resume_session(wz_event_callback_t callback, const char* device_name, int session_id);
int wz_has_session(int session_id);
int wz_send(int session_id, const char* jid, const char* text);
int wz_stop(int session_id);
int wz_shutdown(void);
const char* wz_version(void);
```

### 2.3 Targets de Build

| Target | Plataforma | Libc | Comando |
|--------|------------|------|---------|
| `armv7-unknown-linux-musleabihf` | Harmattan (N9) | musl | `cargo build --target armv7-unknown-linux-musleabihf --release` |
| `armv7-unknown-linux-gnueabihf` | Harmattan (glibc) | glibc | `cargo build --target armv7-unknown-linux-gnueabihf --release` |
| `arm-unknown-linux-musleabi` | Fremantle (N900 ARMv6) | musl | `cargo build --target arm-unknown-linux-musleabi --profile fremantle` |
| `armv7-unknown-linux-musleabihf` | Fremantle (ARMv7) | musl | `cargo build --target armv7-unknown-linux-musleabihf --profile fremantle` |
| `aarch64-unknown-linux-musl` | Nova MeeGo | musl | `cargo build --target aarch64-unknown-linux-musl --release` |

### 2.4 Profile `fremantle` (Otimização RAM)

```toml
[profile.fremantle]
inherits = "release"
opt-level = "z"           # Optimize for size
lto = true
codegen-units = 1
panic = "abort"
strip = true
overflow-checks = false
```

---

## 3. Harmattan (Nokia N9) — Qt 4.7 / QtQuick 1.1

### 3.1 Componentes QML (`com.nokia.meego 1.0`)

| Componente | Uso |
|------------|-----|
| `PageStackWindow` | Janela raiz com stack |
| `Page` | Páginas com `tools` (ToolBar) |
| `ToolBarLayout` + `ToolIcon` | Barra superior |
| `ListView` + `ListModel` | Listas |
| `TextField` / `TextArea` | Input |
| `Dialog` / `QueryDialog` / `InfoBanner` | Diálogos |
| `ProgressBar` | Progresso |

### 3.2 Integração QML (`WazAppCore` Plugin C++)

```qml
import WazAppCore 1.0

WazAppCore {
    id: wazappCore
    onInitializedChanged: { if (initialized) checkAndStartSession() }
    onQrCodeReceived: { qrImage.source = "data:image/png;base64," + base64Png; pairingPage.show() }
    onConnected: { pairingPage.hide(); appWindow.pageStack.push(chatListPage); loadConversations() }
    onMessageReceived: handleIncomingMessage(jid, text, timestamp)
    onError: showError(error)
}

function checkAndStartSession() {
    if (wazappCore.hasSession(1)) resumeSession()
    else startSession()
}

function startSession() { currentSessionId = wazappCore.startSession(qrCallback, "WazApp N9") }
function resumeSession() { currentSessionId = wazappCore.resumeSession(qrCallback, "WazApp N9", 1) }
```

### 3.3 Build Harmattan

```bash
# Target: armv7-unknown-linux-gnueabihf (glibc) ou musleabihf (musl)
rustup target add armv7-unknown-linux-gnueabihf

# Qt 4.7 cross-compile
export CC_armv7_unknown_linux_gnueabihf=arm-linux-gnueabihf-gcc
export CXX_armv7_unknown_linux_gnueabihf=arm-linux-gnueabihf-g++
# ... qmake com mkspec linux-arm-gnueabihf-g++
```

### 3.4 Packaging Harmattan (.deb)

```
Package: wazapp
Architecture: armel
Depends: libc6 (>= 2.11), libstdc++6 (>= 4.5), libqt4-declarative (>= 4.7), 
         libqt4-network (>= 4.7), libqtcore4 (>= 4.7), libqtgui4 (>= 4.7),
         libsqlite3-0, libssl1.0.0, qmlscene
XB-Maemo-Display-Name: WazApp
```

---

## 4. Fremantle (Nokia N900) — Qt 4.6 / QtQuick 1.0

### 4.1 Componentes QML (`com.nokia.maemo 1.0`)

| Harmattan | Fremantle | Notas |
|-----------|-----------|-------|
| `PageStackWindow` | `Window` + `PageStack` | Stack manual |
| `Page` | `Page` (maemo) | Mesmo nome, API diferente |
| `ToolBarLayout` + `ToolIcon` | `ToolBar` + `ToolButton` | API diferente |
| `TextField` / `TextArea` | `TextInput` / `TextEdit` | Nomes diferentes |
| `Dialog` / `InfoBanner` | `Dialog` (maemo) / `Banner` | Hildon style |
| `Menu` / `MenuItem` | `ContextMenu` | Diferente |

### 4.2 Temas (Hildon / GTK-Qt)

```qml
// Cores padrão Nokia N900 (tema Hildon)
property color hildonBg: "#1a1a1a"
property color hildonSurface: "#2a2a2a"
property color hildonText: "#ffffff"
property color hildonTextDim: "#aaaaaa"
property color hildonHighlight: "#3465a4"    // Azul Nokia
property color hildonAccent: "#f57900"       // Laranja Nokia
property string hildonFont: "Nokia Sans"
```

### 4.3 Gestos (Qt.labs.gestures 1.0)

```qml
import Qt.labs.gestures 1.0

SwipeArea {
    anchors.fill: parent
    horizontalSwipe: true
    onSwipeLeft: pageStack.pop()   // Voltar
    onSwipeRight: menu.open()      // Menu
}
```

### 4.2 Build Fremantle (musl + Qt 4.6)

```bash
# Target ARMv6 (N900 original)
rustup target add arm-unknown-linux-musleabi

# Toolchain
sudo apt install gcc-arm-linux-musleabi g++-arm-linux-musleabi \
  libc6-dev-armel-cross libstdc++6-armel-cross \
  qt4-qmake-arm-linux-gnueabi qt4-dev-tools-arm-linux-gnueabi

# Qt 4.6 mkspec
cat > fremantle.conf << EOF
include(/usr/share/qt4/mkspecs/linux-arm-gnueabi-g++/qmake.conf)
QMAKE_CFLAGS = -march=armv6 -mfloat-abi=soft -mthumb
QMAKE_CXXFLAGS = -march=armv6 -mfloat-abi=soft -mthumb
QMAKE_INCDIR_QT = /usr/arm-linux-gnueabi/include/qt4
QMAKE_LIBDIR_QT = /usr/arm-linux-gnueabi/lib
EOF
```

### 4.3 Packaging Fremantle (Aegis)

```xml
<!-- DEBIAN/aegis-manifest -->
<aegis>
  <request>
    <credential name="GRP::network" />
    <credential name="GRP::storage" />
    <credential name="GRP::location" />
    <for path="/usr/bin/wazapp" mode="755" />
    <for path="/usr/lib/libwazapp_core.so" mode="644" />
    <for path="/usr/lib/qt4/plugins/wazapp/*" mode="644" />
    <for path="/usr/share/wazapp/qml/*" mode="644" />
  </request>
</aegis>
```

### 4.4 Otimização RAM (Target < 80 MB RSS)

| Componente | Budget |
|------------|--------|
| wazapp-core (Rust) | 20 MB |
| Qt 4.6 Runtime | 30 MB |
| QML App | 15 MB |
| SQLite (WAL) | 5 MB |
| Buffer Rede | 5 MB |
| Sistema | 10 MB |
| **Total** | **~115 MB** |

```rust
// SQLite otimizado
PRAGMA cache_size = -2048;        -- 2 MB cache
PRAGMA mmap_size = 0;             -- Disable mmap
PRAGMA journal_size_limit = 1048576;

// Rust: single-thread tokio
tokio::runtime::Builder::new_current_thread()
```

---

## 5. Desktop (Tauri 2) — WebView + Native UI

| Feature | Status |
|---------|--------|
| WebView WhatsApp Web | ✅ Issue #1 |
| Tray + Close to Tray | ✅ Issue #2 |
| Notificações Nativas | ✅ Issue #3 |
| Perfis Isolados | ✅ Issue #2 |
| Liquid Glass UI | ✅ SDD Separado |

---

## 6. Matriz de Compatibilidade

| Feature | Harmattan (N9) | Fremantle (N900) | Desktop (Tauri) |
|---------|----------------|------------------|-----------------|
| **QR Pairing** | ✅ | ✅ | ✅ (WebView) |
| **Texto Send/Recv** | ✅ | ✅ | ✅ |
| **Persistência Sessão** | ✅ SQLite WAL | ✅ SQLite WAL | ✅ WebView Profile |
| **Resume Session** | ✅ `wz_resume_session` | ✅ `wz_resume_session` | ✅ WebView cookies |
| **Notificações** | MeeGo Native | libnotify/hildon | DBus/Toast/UN |
| **Badge Tray** | N/A | N/A | ✅ AppIndicator/Toast/Dock |
| **Media (img/audio/doc)** | 🔄 Planned | 🔄 Planned | 🔄 WebView |
| **Grupos** | 🔄 Planned | 🔄 Planned | ✅ WebView |
| **RAM Usage** | < 100 MB | < 80 MB | < 200 MB |

---

## 7. Build Matrix (CI/CD)

```yaml
# .github/workflows/meego.yml
jobs:
  build-harmattan:
    runs-on: ubuntu-latest
    steps:
      - uses: dtolnay/rust-toolchain@stable
        with: { target: armv7-unknown-linux-gnueabihf }
      - run: sudo apt install -y qt4-qmake-arm-linux-gnueabihf qt4-dev-tools-arm-linux-gnueabihf
      - run: cargo build --target armv7-unknown-linux-gnueabihf --release
      - run: ./scripts/build_harmattan.sh
  
  build-fremantle:
    runs-on: ubuntu-latest
    steps:
      - uses: dtolnay/rust-toolchain@stable
        with: { target: arm-unknown-linux-musleabi }
      - run: sudo apt install -y gcc-arm-linux-musleabi qt4-qmake-arm-linux-gnueabi
      - run: cargo build --target arm-unknown-linux-musleabi --profile fremantle
      - run: ./scripts/build_fremantle.sh
  
  build-desktop:
    runs-on: ubuntu-latest
    steps:
      - uses: dtolnay/rust-toolchain@stable
      - run: cargo tauri build --release
```

---

## 8. Roadmap Unificado

| Fase | Entregável | Target |
|------|------------|--------|
| **Fase 1** | Desktop WebView + Tray + Profis | Desktop (Tauri) |
| **Fase 2** | Core Rust (Noise XX + Protobuf + SQLite) | Core |
| **Fase 3** | Harmattan QML + wazapp-core FFI | N9 |
| **Fase 4** | Fremantle Port (Qt 4.6 + musl) | N900 |
| **Fase 5** | Liquid Glass UI (Desktop) | Desktop |
| **Fase 6** | Media Support (img/audio/doc) | All |
| **Fase 7** | Nova MeeGo (Qt6 + ARM64) | Future |

---

## 9. Referências SDD Relacionados

| SDD | Issue | Foco |
|-----|-------|------|
| `SDD_CORE_SESSION.md` | #4 | Core Rust: sessão QR → texto |
| `SDD_CORE_FFI.md` | #5 | FFI C ABI para Qt4/QML |
| `SDD_HARMATTAN_WAZAPP_CORE.md` | #6 | Harmattan QML + wazapp-core |
| `SDD_FREMANTLE_PORT.md` | #7 | Porta N900 (Qt 4.6, musl) |
| `SDD_DESKTOP_WEBVIEW.md` | #1 | Desktop Tauri WebView |
| `SDD_DESKTOP_TRAY_PROFILES.md` | #2 | Tray, Close-to-tray, Perfis |
| `SDD_DESKTOP_NOTIFICATIONS.md` | #3 | Notificações + Badge |
| `SDD_LIQUID_GLASS_RELEASE.md` | - | Rebrand + Release Pipeline |
| `SDD_CORE_FFI.md` | #5 | FFI C ABI Detalhado |
| `SDD_CORE_SESSION.md` | #4 | Core Session Detalhado |

---

## 10. Próximos Passos

1. **Aprovar SDDs** → Criar issues GitHub filhos
2. **CI/CD** → Ativar matrix build (Harmattan + Fremantle + Desktop)
3. **Sprint 1** → Core Rust + FFI + CI (Fases 1-2)
4. **Sprint 2** → Harmattan QML Integration (Fase 3)
5. **Sprint 3** → Fremantle Port (Fase 4)
6. **Sprint 4** → Desktop Polish + Liquid Glass (Fases 1, 5)

---

**Aprovação**: _________________________  **Data**: _______________

**Tech Lead**: _________________________  **Data**: _______________

**Product Owner**: _________________________  **Data**: _______________
