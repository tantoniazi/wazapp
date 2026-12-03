# SDD — WazApp: Porta para Maemo 5 Fremantle (Nokia N900)

> **Versão**: 1.0  
> **Data**: 2026-11-02  
> **Status**: Draft — Aguardando Aprovação  
> **Issue**: #7 — Maemo: porta para o Nokia N900 (Fremantle)  
> **Labels**: `epic/maemo`, `fase-4`

---

## 1. Visão Geral

| Item | Detalhe |
|------|---------|
| **Produto** | WazApp — Cliente WhatsApp nativo para Nokia N900 |
| **Plataforma Alvo** | Maemo 5 Fremantle (ARMv6/ARMv7, Qt 4.6, 256 MB RAM) |
| **Kernel** | Linux 2.6.28 (omap) |
| **Libc** | **musl** (musl-libc, não glibc) |
| **Qt** | **4.6.2** (Qt 4.6, não 4.7 como Harmattan) |
| **QtQuick** | **1.0** (não 1.1) |
| **Armazenamento** | SQLite (WAL) — otimizado para flash NAND |
| **Licença** | GPL-2.0-or-later |

### Diferenças Chave vs Harmattan (N9)

| Aspecto | Harmattan (N9) | Fremantle (N900) |
|---------|----------------|------------------|
| **Qt** | 4.7.4 | **4.6.2** |
| **QtQuick** | 1.1 | **1.0** |
| **RAM** | 256-512 MB | **256 MB** (compartilhada) |
| **Libc** | glibc 2.11 | **musl** (ou eglibc legacy) |
| **Componentes** | `com.nokia.meego 1.0` | **`com.nokia.maemo 1.0`** |
| **Temas** | MeeGo Touch | **Hildon / GTK-Qt engine** |
| **Notificações** | MeeGo Notifications | **libnotify / hildon-banner** |
| **Packaging** | .deb (armel) | **.deb (armel) + aegis manifest** |

---

## 2. Arquitetura Adaptada

```
┌─────────────────────────────────────────────────────────────────┐
│                      wazapp-core (Rust)                         │
│  ┌──────────┐ ┌──────────┐ ┌──────────┐ ┌──────────┐          │
│  │  Crypto  │ │ Protocol │ │ Session  │ │  Store   │          │
│  │ Ed25519  │ │  Noise   │ │ Lifecycle│ │ SQLite   │          │
│  │ X25519   │ │  XX      │ │  State   │ │  (WAL)   │          │
│  └──────────┘ └──────────┘ └──────────┘ └──────────┘          │
│         ▲              ▲              ▲              ▲         │
│         │ C FFI        │              │              │         │
│         ▼              ▼              ▼              ▼         │
└─────────│──────────────│──────────────│──────────────│─────────┘
          │              │              │              │
    ┌─────┴─────┐  ┌─────┴─────┐  ┌─────┴─────┐  ┌─────┴─────┐
    │  Maemo    │  │  Desktop  │  │  Tests    │  │  Future   │
    │  Fremantle│  │  (Tauri)  │  │  (C API)  │  │  Ports    │
    │  (QML)    │  │  (Vue)    │  │           │  │           │
    └───────────┘  └───────────┘  └───────────┘  └───────────┘
```

### wazapp-core (Rust) — Adaptations for Fremantle

| Mudança | Detalhe |
|---------|---------|
| **Target** | `arm-unknown-linux-musleabi` (ARMv6) ou `armv7-unknown-linux-musleabihf` (ARMv7) |
| **TLS** | **rustls** (não native-tls) — sem OpenSSL dependency |
| **SQLite** | `rusqlite` com `bundled` feature — statically linked |
| **Async** | `tokio` com `rt-multi-thread` — single thread para economizar RAM |
| **Logging** | `tracing` com `fmt` minimal — sem file appender (stdout only) |
| **Profile** | `opt-level = "z"` (optimize for size) + `lto = true` |

---

## 3. QML UI — Adaptação para Fremantle (Qt 4.6 / QtQuick 1.0)

### 3.1 Mudanças de Import

```qml
// Harmattan (Qt 4.7 / QtQuick 1.1)
import QtQuick 1.1
import com.nokia.meego 1.0

// Fremantle (Qt 4.6 / QtQuick 1.0)
import QtQuick 1.0
import com.nokia.maemo 1.0
import Qt.labs.gestures 1.0  // Para gestos swipe
```

### 3.2 Componentes Mapeados

| Harmattan (Meego) | Fremantle (Maemo) | Notas |
|-------------------|-------------------|-------|
| `PageStackWindow` | `Window` + `PageStack` | Manual stack management |
| `Page` | `Page` (maemo) | Mesmo nome, API diferente |
| `ToolBarLayout` + `ToolIcon` | `ToolBar` + `ToolButton` | API diferente |
| `ListView` + `ListModel` | `ListView` + `ListModel` | Igual |
| `TextField` / `TextArea` | `TextInput` / `TextEdit` | Nomes diferentes |
| `Dialog` / `QueryDialog` | `Dialog` (maemo) | `hildon` style |
| `InfoBanner` | `Banner` (hildon) | `hildon-banner` |
| `ProgressBar` | `ProgressBar` | Igual |
| `Menu` / `MenuLayout` / `MenuItem` | `Menu` / `MenuItem` | `ContextMenu` |

### 3.3 Temas e Estilo (Hildon / GTK-Qt)

```qml
// Fremantle usa cores do tema Hildon (derivado do GTK)
// Cores padrão do tema Nokia N900
property color hildonBg: "#1a1a1a"           // Fundo escuro
property color hildonSurface: "#2a2a2a"      // Superfície
property color hildonText: "#ffffff"         // Texto principal
property color hildonTextDim: "#aaaaaa"      // Texto secundário
property color hildonHighlight: "#3465a4"    // Azul Nokia (GTK default)
property color hildonBorder: "#444444"       // Bordas
property color hildonAccent: "#f57900"       // Laranja Nokia (brand)

// Fonte padrão do N900
property string hildonFont: "Nokia Sans"     // Ou "DejaVu Sans"
property int hildonFontSize: 17              // Base
```

### 3.4 Gestos (Qt.labs.gestures 1.0)

```qml
// Swipe gestures para navegação (volta, menu)
import Qt.labs.gestures 1.0

// SwipeArea para "voltar" (swipe da esquerda)
SwipeArea {
    anchors.fill: parent
    horizontalSwipe: true
    onSwipeLeft: pageStack.pop()  // Voltar
    onSwipeRight: menu.open()     // Abrir menu
}

// TapAndHold para menu contextual
TapAndHold {
    onActivated: contextMenu.open()
}
```

---

## 4. Build System — Cross-Compile para Fremantle

### 4.1 Target Rust

```bash
# ARMv6 (N900 original) - musl
rustup target add arm-unknown-linux-musleabi

# ARMv7 (se kernel suportar) - musl hardfloat
rustup target add armv7-unknown-linux-musleabihf
```

### 4.2 Toolchain

```bash
# Ubuntu/Debian host
sudo apt update && sudo apt install -y \
  gcc-arm-linux-musleabi g++-arm-linux-musleabi \
  libc6-dev-armel-cross libstdc++6-armel-cross \
  # Qt 4.6 para ARM (precisa compilar ou usar sysroot do SDK Fremantle)
  qt4-qmake-arm-linux-gnueabi qt4-dev-tools-arm-linux-gnueabi

# Ou usar Scratchbox2 (recomendado para Fremantle)
sudo apt install scratchbox2 qemu-user-static
```

### 4.3 Variáveis de Ambiente

```bash
export CC_arm_unknown_linux_musleabi=arm-linux-musleabi-gcc
export CXX_arm_unknown_linux_musleabi=arm-linux-musleabi-g++
export CARGO_TARGET_ARM_UNKNOWN_LINUX_MUSLEABI_LINKER=arm-linux-musleabi-gcc
export CARGO_TARGET_ARMV7_UNKNOWN_LINUX_MUSLEABIHF_LINKER=arm-linux-musleabihf-gcc
export PKG_CONFIG_ALLOW_CROSS=1
export PKG_CONFIG_SYSROOT_DIR=/usr/arm-linux-gnueabi
export PKG_CONFIG_PATH=/usr/arm-linux-gnueabi/usr/lib/pkgconfig:/usr/arm-linux-gnueabi/usr/share/pkgconfig

# Qt 4.6 mkspec para ARM
export QMAKESPEC=/usr/share/qt4/mkspecs/linux-arm-gnueabi-g++
```

### 4.4 Cargo.toml — Profile para Fremantle

```toml
[profile.fremantle]
inherits = "release"
opt-level = "z"           # Optimize for size
lto = true                # Link-time optimization
codegen-units = 1         # Single codegen unit
panic = "abort"           # Smaller binary
strip = true              # Strip symbols
overflow-checks = false   # Disable overflow checks for size

[target.arm-unknown-linux-musleabi]
linker = "arm-linux-musleabi-gcc"
rustflags = [
  "-C", "link-arg=-s",           # Strip
  "-C", "link-arg=-Wl,--gc-sections",  # GC sections
  "-C", "target-feature=-neon",  # Disable NEON (ARMv6)
]

[target.armv7-unknown-linux-musleabihf]
linker = "arm-linux-musleabihf-gcc"
rustflags = [
  "-C", "link-arg=-s",
  "-C", "link-arg=-Wl,--gc-sections",
]
```

### 4.5 Qt 4.6 QML Plugin Build

```bash
# scripts/build_fremantle.sh
#!/bin/bash
set -e

echo "=== Building WazApp for Fremantle (N900) ==="

PROJECT_ROOT="$(dirname "$0")/.."
CORE_DIR="$PROJECT_ROOT/wazapp-core"
PLUGIN_DIR="$PROJECT_ROOT/src/wazapp-core-plugin"
APP_DIR="$PROJECT_ROOT/src/accounts/qml/wazapp-fremantle"
OUT_DIR="$PROJECT_ROOT/dist/fremantle"
PACKAGE_DIR="$PROJECT_ROOT/dist/fremantle-package"

# 1. Build wazapp-core para ARM (musl)
cd "$CORE_DIR"
cargo build --target arm-unknown-linux-musleabi --profile fremantle

# 2. Build QML plugin para ARM (Qt 4.6)
cd "$PLUGIN_DIR"
cat > fremantle.conf << EOF
include(/usr/share/qt4/mkspecs/linux-arm-gnueabi-g++/qmake.conf)

QMAKE_CC = arm-linux-gnueabi-gcc
QMAKE_CXX = arm-linux-gnueabi-g++
QMAKE_LINK = arm-linux-gnueabi-g++
QMAKE_LINK_C = arm-linux-gnueabi-gcc
QMAKE_LINK_C_SHLIB = arm-linux-gnueabi-gcc
QMAKE_AR = arm-linux-gnueabi-ar cqs
QMAKE_OBJCOPY = arm-linux-gnueabi-objcopy
QMAKE_STRIP = arm-linux-gnueabi-strip

QMAKE_CFLAGS = -march=armv6 -mfloat-abi=soft -mthumb
QMAKE_CXXFLAGS = -march=armv6 -mfloat-abi=soft -mthumb
QMAKE_LFLAGS = -Wl,-O1 -Wl,--as-needed

QMAKE_INCDIR_QT = /usr/arm-linux-gnueabi/include/qt4
QMAKE_LIBDIR_QT = /usr/arm-linux-gnueabi/lib
EOF

QMAKESPEC="$PWD/fremantle.conf" qmake wazappcoreplugin.pro
make -j$(nproc)

# 3. Copiar artifacts
mkdir -p "$OUT_DIR/usr/lib"
mkdir -p "$OUT_DIR/usr/lib/qt4/plugins/wazapp"
mkdir -p "$OUT_DIR/usr/share/wazapp/qml"
mkdir -p "$OUT_DIR/usr/share/wazapp/images"

cp "$CORE_DIR/target/arm-unknown-linux-musleabi/fremantle/libwazapp_core.so" "$OUT_DIR/usr/lib/"
cp "$CORE_DIR/include/wazapp_core.h" "$OUT_DIR/usr/include/"
cp "$PLUGIN_DIR/libwazappcoreplugin.so" "$OUT_DIR/usr/lib/qt4/plugins/wazapp/"
cp "$PLUGIN_DIR/qmldir" "$OUT_DIR/usr/lib/qt4/plugins/wazapp/"
cp -r "$APP_DIR"/* "$OUT_DIR/usr/share/wazapp/qml/"

# 4. Criar .deb Fremantle
# ... (ver seção 5)
```

---

## 5. Packaging — .deb Fremantle (Aegis)

### 5.1 Estrutura do Pacote

```
wazapp-fremantle_1.0.0_armel.deb
├── DEBIAN/
│   ├── control
│   ├── preinst
│   ├── postinst
│   ├── prerm
│   ├── postrm
│   ├── conffiles
│   └── aegis-manifest
├── usr/
│   ├── lib/
│   │   └── libwazapp_core.so
│   ├── lib/qt4/plugins/wazapp/
│   │   ├── libwazappcoreplugin.so
│   │   └── qmldir
│   ├── share/wazapp/qml/
│   │   ├── main.qml
│   │   ├── pages/
│   │   ├── components/
│   │   └── images/
│   ├── share/applications/wazapp.desktop
│   ├── share/icons/hicolor/80x80/apps/wazapp.png
│   └── share/pixmaps/wazapp.png
```

### 5.2 DEBIAN/control (Fremantle)

```
Package: wazapp
Version: 1.0.0
Section: user/communication
Priority: optional
Architecture: armel
Depends: libc6 (>= 2.10), libqtcore4 (>= 4.6.2), libqtgui4 (>= 4.6.2), 
         libqtnetwork4 (>= 4.6.2), libqtdbus4 (>= 4.6.2),
         libsqlite3-0, libssl0.9.8, libstdc++6 (>= 4.4),
         hildon-libs, libnotify1
Maintainer: WazApp Team <tarek@wazapp.im>
Description: WazApp - WhatsApp client for Nokia N900
 Unofficial WhatsApp client for Maemo 5 Fremantle (Nokia N900).
 Implements WhatsApp Web Linked Device protocol via Rust core.
 Features: QR pairing, messaging, media, groups, notifications.
XB-Maemo-Display-Name: WazApp
XB-Maemo-Icon-26: /usr/share/icons/hicolor/26x26/apps/wazapp.png
XB-Maemo-Icon-40: /usr/share/icons/hicolor/40x40/apps/wazapp.png
XB-Maemo-Icon-48: /usr/share/icons/hicolor/48x48/apps/wazapp.png
```

### 5.3 Aegis Manifest (DEBIAN/aegis-manifest)

```xml
<aegis>
  <request>
    <credential name="GRP::video" />
    <credential name="GRP::audio" />
    <credential name="GRP::network" />
    <credential name="GRP::location" />
    <credential name="GRP::bluetooth" />
    <credential name="GRP::storage" />
    <credential name="GRP::contacts" />
    <credential name="GRP::calendar" />
    <credential name="GRP::messages" />
    <credential name="GRP::call" />
    <credential name="GRP::camera" />
    <credential name="GRP::microphone" />
    <credential name="GRP::system" />
    <credential name="GRP::settings" />
    <for path="/usr/bin/wazapp" mode="755" />
    <for path="/usr/lib/libwazapp_core.so" mode="644" />
    <for path="/usr/lib/qt4/plugins/wazapp/libwazappcoreplugin.so" mode="644" />
    <for path="/usr/share/wazapp/qml/*" mode="644" />
    <for path="/usr/share/applications/wazapp.desktop" mode="644" />
    <for path="/usr/share/icons/hicolor/*/apps/wazapp.png" mode="644" />
  </request>
</aegis>
```

### 5.4 Desktop Entry (Fremantle)

```desktop
[Desktop Entry]
Type=Application
Name=WazApp
GenericName=WhatsApp Client
Comment=WhatsApp client for Nokia N900
Exec=/usr/bin/wazapp
Icon=wazapp
Terminal=false
Type=Application
Categories=Network;InstantMessaging;
X-Maemo-Service=wazapp
X-Osso-Service=wazapp
```

---

## 6. Otimização de RAM (256 MB Budget)

### 6.1 Orçamento de Memória (Target: < 80 MB RSS)

| Componente | Budget | Estratégia |
|------------|--------|------------|
| **wazapp-core (Rust)** | 20 MB | `opt-level=z`, LTO, single-thread tokio |
| **Qt 4.6 Runtime** | 30 MB | Minimal Qt (no QtWebKit, no QtOpenGL) |
| **QML App** | 15 MB | Imagens comprimidas, lazy loading |
| **SQLite (WAL)** | 5 MB | `PRAGMA cache_size = -2048` (2 MB) |
| **Buffer Rede** | 5 MB | `SO_RCVBUF=64KB`, `SO_SNDBUF=64KB` |
| **Sistema/Overhead** | 10 MB | Kernel, systemd, D-Bus |
| **Total** | **~115 MB** | Margem para sistema |

### 6.2 Otimizações SQLite

```rust
// wazapp-core/src/store/mod.rs — Config para baixa RAM
conn.execute_batch(r#"
    PRAGMA journal_mode = WAL;
    PRAGMA synchronous = NORMAL;
    PRAGMA cache_size = -2048;        -- 2 MB cache
    PRAGMA page_size = 4096;
    PRAGMA temp_store = MEMORY;
    PRAGMA mmap_size = 0;             -- Disable mmap (save RAM)
    PRAGMA locking_mode = EXCLUSIVE;
    PRAGMA journal_size_limit = 1048576;  -- 1 MB WAL limit
"#)?;
```

### 6.3 Otimizações Rust

```rust
// wazapp-core/src/main.rs — Config para baixa RAM
fn get_runtime() -> &'static tokio::runtime::Runtime {
    TOKIO_RUNTIME.get_or_init(|| {
        tokio::runtime::Builder::new_current_thread()  // Single thread!
            .enable_io()
            .enable_time()
            .max_blocking_threads(2)
            .build()
            .expect("Failed to create Tokio runtime")
    })
}

// Buffer sizes pequenos
const RECV_BUFFER_SIZE: usize = 8 * 1024;   // 8 KB
const SEND_BUFFER_SIZE: usize = 8 * 1024;   // 8 KB
```

---

## 7. Testes no N900

### 7.1 Deploy

```bash
# No host
scp dist/wazapp_1.0.0_armel.deb root@n900:/tmp/

# No N900 (via SSH)
ssh root@n900
dpkg -i /tmp/wazapp_1.0.0_armel.deb

# Verificar instalação
dpkg -l | grep wazapp
ls -la /usr/lib/libwazapp_core.so
ls -la /usr/lib/qt4/plugins/wazapp/
```

### 7.2 Execução e Debug

```bash
# No N900
export QT_LOGGING_RULES="*.debug=true"
export RUST_LOG=info
export QT_QUICK_BACKEND=software  # Se OpenGL falhar

# Executar
wazapp  # Ou: qmlscene /usr/share/wazapp/qml/main.qml

# Monitorar memória
watch -n 1 'ps aux | grep wazapp'
cat /proc/$(pidof wazapp)/status | grep -E 'VmRSS|VmSize'
```

### 7.3 Testes de Aceite (Critérios do Issue #7)

| Teste | Critério | Como Verificar |
|-------|----------|----------------|
| **UI QML** | Interface carrega, navegação funciona | Navegar: Pairing → ChatList → Chat → Settings |
| **RAM** | < 80 MB RSS em uso leve | `ps aux | grep wazapp` → RSS < 80 MB |
| **Sessão** | QR pairing → conectado → reconexão após reboot | Scan QR → msg → reboot → auto-reconnect |
| **.deb** | Instala sem erros no N900 | `dpkg -i` → sucesso; `aegis-check` passa |
| **Bateria** | 2h uso leve sem drenar > 10% | Carregar 100% → 2h chat leve → > 90% |

### 7.3 Script de Teste Automatizado

```bash
#!/bin/bash
# scripts/test_fremantle.sh — Executa no N900 via SSH

set -e

echo "=== Teste de Memória ==="
RSS=$(ps aux | grep '[w]azapp' | awk '{print $6}')
echo "RSS: ${RSS} KB"
if [ "$RSS" -gt 81920 ]; then
    echo "FAIL: RSS > 80 MB"
    exit 1
fi
echo "PASS: RSS < 80 MB"

echo "=== Teste de Sessão ==="
# Verificar se sessão persiste
if [ -f ~/.local/share/wazapp/sessions.db ]; then
    echo "PASS: Sessão salva"
else
    echo "FAIL: Sessão não encontrada"
    exit 1
fi

echo "=== Teste de Bateria (simulado) ==="
# Medir consumo em 2h seria manual
echo "MANUAL: Carregar 100% -> 2h uso leve -> verificar > 90%"

echo "=== Todos os testes automáticos passaram ==="
```

---

## 8. Cronograma (4 Semanas)

| Semana | Entregável | Critério |
|--------|------------|----------|
| **1** | **Core Build** | `wazapp-core` compila para `arm-unknown-linux-musleabi`; testes unitários passam |
| **2** | **Plugin + QML** | Plugin Qt 4.6 compila; QML Fremantle carrega no emulador Scratchbox |
| **3** | **Packaging + Device** | `.deb` Fremantle instalável no N900 real; UI carrega; QR pairing funciona |
| **4** | **Otimização + Testes** | RAM < 80 MB; bateria 2h; `.deb` assinado; documentação |

---

## 9. Entregáveis

| Artefato | Local |
|----------|-------|
| `wazapp-core` (ARM musl) | `wazapp-core/target/arm-unknown-linux-musleabi/fremantle/` |
| QML Plugin (Qt 4.6) | `src/wazapp-core-plugin/libwazappcoreplugin.so` |
| QML App (Fremantle) | `src/accounts/qml/wazapp-fremantle/` |
| `.deb` Fremantle | `dist/wazapp_1.0.0_armel.deb` |
| Aegis Manifest | `DEBIAN/aegis-manifest` |
| Scripts de Build | `scripts/build_fremantle.sh` |
| Scripts de Teste | `scripts/test_fremantle.sh` |
| Documentação | `docs/FREMANTLE_PORT.md` |

---

## 10. Aprovação

**Tech Lead**: _________________________  **Data**: _______________

**Product Owner**: _________________________  **Data**: _______________

---

**Referência**: Issue #7 — https://github.com/tantoniazi/wazapp/issues/7
