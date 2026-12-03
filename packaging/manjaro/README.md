# WazApp Core - Manjaro/Arch Linux Package

## Overview

This package provides the `wazapp-core` shared library for WhatsApp Web linked device protocol implementation in Rust, with C ABI for QML/Qt integration.

## Building from Source

### Quick Build (Development)
```bash
cd wazapp-core
cargo build --release
```

### Install Locally (without package manager)
```bash
cd packaging/manjaro
sudo ./install_local.sh --dev
```

### Build Arch/Manjaro Package (PKGBUILD)
```bash
cd packaging/manjaro
makepkg -si
```

## Installed Files

| File | Purpose |
|------|---------|
| `/usr/lib/libwazapp_core.so` | Dynamic library |
| `/usr/lib/libwazapp_core.a` | Static library |
| `/usr/include/wazapp_core.h` | C header for FFI |
| `/usr/lib/pkgconfig/wazapp-core.pc` | pkg-config file |
| `/usr/lib/qt5/plugins/wazapp/libwazappcoreplugin.so` | QML plugin (if Qt5 available) |
| `/usr/lib/qt5/plugins/wazapp/qmldir` | QML module definition |

## C API

```c
#include <wazapp_core.h>

// Initialize library (call once)
int wz_init(void);

// Start WhatsApp session (QR pairing or resume)
int wz_start(wz_event_callback_t callback, const char* device_name);

// Send text message
int wz_send(int session_id, const char* jid, const char* text);

// Stop session
int wz_stop(int session_id);

// Shutdown library
int wz_shutdown(void);

// Get version
const char* wz_version(void);
```

## Event Callback

```c
typedef void (*wz_event_callback_t)(uint32_t event_type, const char* payload);

enum {
    WZ_EVENT_QR_CODE   = 1,  // payload: base64 PNG
    WZ_EVENT_CONNECTED = 2,  // payload: empty
    WZ_EVENT_MESSAGE   = 3,  // payload: "jid|text|timestamp"
    WZ_EVENT_ERROR     = 4,  // payload: error string
    WZ_EVENT_CLOSED    = 5,  // payload: empty
};
```

## QML Usage (Harmattan/N9)

```qml
import WazAppCore 1.0

WazAppCore {
    id: wazappCore
    onQrCodeReceived: { qrImage.source = "data:image/png;base64," + base64Png }
    onConnected: { /* switch to chat view */ }
    onMessageReceived: { chatModel.append({jid, text, timestamp}) }
    onError: { showNotification("Error: " + error) }
}

// Start session
wazappCore.startSession(callback, "WazApp N9")
```

## Testing

```bash
# Compile test program
gcc test.c -I/usr/include -L/usr/lib -lwazapp_core -o test_wazapp

# Run
LD_LIBRARY_PATH=/usr/lib ./test_wazapp
```

## Dependencies

### Runtime
- glibc
- gcc-libs
- sqlite
- openssl

### Build
- rust (stable)
- cargo
- pkg-config
- clang (for ring)

### Optional (QML plugin)
- qt5-base
- qt5-declarative

## Architecture Support

- `x86_64` - Desktop (primary)
- `aarch64` - ARM64 devices
- `armv7h` - Harmattan/N9 (requires cross-compilation)

## Cross-compilation for Harmattan (ARMv7)

```bash
# Install cross-compiler
sudo pacman -S arm-linux-musleabihf-gcc musl

# Add Rust target
rustup target add armv7-unknown-linux-musleabihf

# Build
cd wazapp-core
CC_armv7_unknown_linux_musleabihf=arm-linux-musleabihf-gcc \
CARGO_TARGET_ARMV7_UNKNOWN_LINUX_MUSLEABIHF_LINKER=arm-linux-musleabihf-gcc \
cargo build --target armv7-unknown-linux-musleabihf --release
```

## License

GPL-2.0-or-later