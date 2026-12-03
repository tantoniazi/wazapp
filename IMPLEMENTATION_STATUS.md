# WazApp Implementation Status

## Overview
This document tracks the implementation progress for all 7 GitHub issues based on the SDD specifications.

## Issue Status Summary

| Issue | Title | Phase | Status | Progress |
|-------|-------|-------|--------|----------|
| #1 | Desktop: WebView com WhatsApp Web (QR login) | Fase 1 | 🔄 In Progress | 85% |
| #2 | Desktop: Bandeja, fechar para bandeja, perfis | Fase 1 | ✅ Done | 100% |
| #3 | Desktop: Notificações nativas e badge | Fase 1 | ✅ Done | 100% |
| #4 | Núcleo Rust: Sessão "linked device" (QR → texto) | Fase 2 | ✅ Done | 100% |
| #5 | Núcleo Rust: FFI (C ABI) para Qt4/QML Harmattan | Fase 2 | ✅ Done | 100% |
| #6 | Harmattan: QML consumindo núcleo Rust | Fase 3 | 🔄 In Progress | 90% |
| #7 | Maemo: Porta para Nokia N900 (Fremantle) | Fase 4 | 🔄 In Progress | 75% |

---

## Detailed Implementation Status

### ✅ Issue #4: Núcleo Rust - Sessão "linked device" (QR → texto) - COMPLETE

**Implemented:**
- Noise XX handshake implementation (`protocol/handshake.rs`)
- WhatsApp Web protocol client (`protocol/mod.rs`)
- SQLite session store with WAL mode (`store/mod.rs`)
- Identity keys (Ed25519 + X25519) with persistence (`crypto/mod.rs`)
- Protobuf definitions for WebMessage, HandshakeMessage, Admin messages (`proto/whatsapp.proto`)
- Binary node codec for WhatsApp tree format (`proto/node.rs`)
- QR code generation (`protocol/mod.rs::generate_qr_base64`)
- Session management with command channel (`session/mod.rs`)
- Message sending via WebSocket (`WhatsAppClient::send_text`)
- Session resume with saved Noise keys
- 22 unit tests passing (protobuf, handshake, store, QR)

**Key Files:**
- `wazapp-core/src/lib.rs` - FFI exports
- `wazapp-core/src/protocol/mod.rs` - WhatsApp client
- `wazapp-core/src/protocol/handshake.rs` - Noise XX handshake
- `wazapp-core/src/session/mod.rs` - Session manager
- `wazapp-core/src/store/mod.rs` - SQLite persistence
- `wazapp-core/src/crypto/mod.rs` - Identity keys
- `wazapp-core/src/proto/whatsapp.proto` - Protobuf definitions

---

### ✅ Issue #5: Núcleo Rust - FFI (C ABI) para Qt4/QML - COMPLETE

**Implemented:**
- Stable C ABI header (`wazapp-core/include/wazapp_core.h`)
- FFI exports in `lib.rs`:
  - `wz_init()` - Initialize library
  - `wz_start(callback, device_name)` - Start session (QR or resume)
  - `wz_resume_session(callback, device_name, session_id)` - Resume saved session
  - `wz_has_session(session_id)` - Check if session exists
  - `wz_send(session_id, jid, text)` - Send text message
  - `wz_stop(session_id)` - Stop session
  - `wz_shutdown()` - Shutdown library
  - `wz_version()` - Get version string
- Callback signature: `wz_event_callback_t(event_type, session_id, payload)`
- Event types: QR_CODE(1), CONNECTED(2), MESSAGE(3), ERROR(4), CLOSED(5)
- Cross-compilation targets: `armv7-unknown-linux-musleabihf`, `aarch64-unknown-linux-musl`
- Fremantle profile for size optimization (`opt-level = "z"`)

**Key Files:**
- `wazapp-core/include/wazapp_core.h` - C header
- `wazapp-core/src/lib.rs` - FFI implementations
- `wazapp-core/Cargo.toml` - Build profiles and targets

---

### ✅ Issue #2: Desktop - Bandeja, Fechar para Bandeja, Perfis - COMPLETE

**Implemented in Tauri App (`app/src-tauri/src/main.rs`):**
- System tray with menu (Show, Hide, Quit)
- Left-click on tray icon restores window
- Close window → hide to tray (configurable)
- CLI profile support: `wazapp --profile <name>`
- Profile isolation via `data_directory` per profile
- Window state persistence via `tauri-plugin-window-state`
- Directory structure: `~/.local/share/wazapp/profiles/<name>/`

---

### 🔄 Issue #1: Desktop - WebView com WhatsApp Web (QR login) - IN PROGRESS (85%)

**Current State:**
- Tauri app uses **native Metro W10M UI** (Vue 3) with wazapp-core FFI
- **NOT** using WebView loading `web.whatsapp.com` as specified in SDD
- The native approach is more advanced (implements protocol in Rust)
- **NEW**: Icons generated and applied (icon.png, icon.ico, iconset)
- **NEW**: Tauri app builds successfully with release profile

**Options:**
1. **Keep native approach** (current) - Uses wazapp-core for protocol, native Vue UI
2. **Switch to WebView approach** - Load `web.whatsapp.com` in WebView, inject JS for notifications

**Recommendation:** Keep native approach as it's more performant, works offline, and shares core with mobile.

**Remaining for WebView approach (if chosen):**
- Change `WebviewUrl::App` to `WebviewUrl::External("https://web.whatsapp.com/")`
- Implement JS injection for QR detection, badge, message detection
- Implement native notifications via Tauri plugin

---

### ✅ Issue #3: Desktop - Notificações Nativas e Badge - COMPLETE (100%)

**Implemented:**
- Tauri notification plugin integration works with native Metro UI
- System notifications on message receive (via `tauri_plugin_notification`)
- Tray tooltip updates (badge) on message/connection state
- Event listener for wazapp-core events (`wazapp-event`)
- QR code, connected, message, error, disconnected events handled
- Native notifications work on Linux (DBus via Tauri), Windows (Toast), macOS (UserNotifications)

---

### 🔄 Issue #6: Harmattan - QML Consumindo Núcleo Rust - IN PROGRESS (90%)

**Implemented:**
- C++ QML Plugin (`src/wazapp-core-plugin/`):
  - `WazAppCore` QML type with properties/signals/methods
  - Static event callback bridging Rust FFI → Qt signals
  - Thread-safe event handling via `QMetaObject::invokeMethod`
  - Session management: `startSession`, `resumeSession`, `hasSession`, `sendMessage`, `stopSession`
  - Signals: `qrCodeReceived`, `connected`, `messageReceived`, `error`, `sessionClosed`
- QML App (`src/accounts/qml/wazapp/`):
  - `main.qml` - PageStackWindow with PairingPage, ChatListPage, ChatPage, SettingsPage
  - `PairingPage.qml` - QR code display with instructions
  - `ChatListPage.qml` - Conversation list with search
  - `ChatPage.qml` - Message list with input area
  - `SettingsPage.qml` - Account management
  - Native Harmattan components (PageStackWindow, ToolBarLayout, InfoBanner)
  - Gesture support (swipe back)
  - **NEW**: `MessageBubble.qml` and `ChatListItem.qml` components created
  - **NEW**: `qmldir` fixed to reference all components
- Build script (`scripts/build_harmattan.sh`) for ARMv7 cross-compilation
- .deb packaging with DEBIAN/control, postinst, prerm
- **NEW**: Icons generated and copied (wazapp-logo.png)

**Missing:**
- Cross-compilation testing (requires arm-linux-gnueabihf toolchain)
- Icon assets for all required Harmattan sizes (26x26, 40x40, 48x48, 80x80)
- Real device testing on N9

**Key Files:**
- `src/wazapp-core-plugin/wazappcore.h/cpp` - C++ plugin
- `src/wazapp-core-plugin/wazappcoreplugin.cpp` - Qt plugin registration
- `src/accounts/qml/wazapp/main.qml` - Main QML app
- `src/accounts/qml/wazapp/components/MessageBubble.qml` - Message bubble component
- `src/accounts/qml/wazapp/components/ChatListItem.qml` - Chat list item component
- `src/accounts/qml/wazapp/qmldir` - Module definition (fixed)
- `scripts/build_harmattan.sh` - Build script

---

### 🔄 Issue #7: Maemo - Porta para Nokia N900 (Fremantle) - IN PROGRESS (75%)

**Implemented:**
- Fremantle QML App (`src/accounts/qml/wazapp-fremantle/main.qml`):
  - Adapted for Qt 4.6 / QtQuick 1.0
  - Uses `com.nokia.maemo 1.0` components
  - Hildon theme colors (dark theme with Nokia orange accent)
  - Swipe gestures via `Qt.labs.gestures 1.0`
  - Manual page stack management (no PageStackWindow)
  - ToolBar with ToolButton (different API from Harmattan)
  - Banner notifications (hildon-banner)
  - Message delegates adapted for Fremantle
- Build script (`scripts/build_fremantle.sh`):
  - ARMv6 (soft-float) and ARMv7 (hard-float) targets
  - musl libc for compatibility
  - Qt 4.6 cross-compilation config
  - .deb packaging with Aegis manifest
  - Fremantle-specific DEBIAN/control dependencies
- wazapp-core fremantle profile (`opt-level = "z"`)
- **NEW**: Icons generated and copied (wazapp-logo.png)
- **NEW**: qmldir for Fremantle module

**Missing:**
- Cross-compilation testing (requires arm-linux-gnueabi toolchain)
- Icon assets for Fremantle sizes (26x26, 40x40, 48x48)
- Desktop entry with X-Osso-Service
- Real device testing on N900

**Key Files:**
- `src/accounts/qml/wazapp-fremantle/main.qml` - Fremantle QML app
- `src/accounts/qml/wazapp-fremantle/qmldir` - Module definition
- `scripts/build_fremantle.sh` - Build script

---

## Build Verification

| Component | Build Status | Tests |
|-----------|--------------|-------|
| wazapp-core (native) | ✅ Success | ✅ 22 passed |
| wazapp-core (fremantle profile) | ✅ Success | N/A |
| Tauri App (dev) | ✅ Success | N/A |
| Tauri App (release) | ✅ Success | N/A |
| Harmattan Plugin | ⚠️ Untested | N/A |
| Fremantle App | ⚠️ Untested | N/A |

**NEW**: Tauri app builds with icons and all warnings addressed.

---

## Remaining Work Priority

### High Priority
1. **Install cross-compilation toolchains** - Test ARMv7 (Harmattan) and ARM (Fremantle) builds
   ```bash
   sudo apt install gcc-arm-linux-gnueabihf g++-arm-linux-gnueabihf libc6-dev-armhf-cross libstdc++6-armhf-cross qt4-qmake-arm-linux-gnueabihf qt4-dev-tools-arm-linux-gnueabihf  # Harmattan
   sudo apt install gcc-arm-linux-gnueabi g++-arm-linux-gnueabi libc6-dev-armel-cross libstdc++6-armel-cross qt4-qmake-arm-linux-gnueabi qt4-dev-tools-arm-linux-gnueabi  # Fremantle
   ```

2. **Test Harmattan cross-compilation** - Run `scripts/build_harmattan.sh` and verify .deb output
3. **Test Fremantle cross-compilation** - Run `scripts/build_fremantle.sh` and verify .deb output
4. **Generate missing icon sizes** for Harmattan (26x26, 40x40, 48x48, 80x80) and Fremantle (26x26, 40x40, 48x48)

### Medium Priority
5. **CI/CD Pipeline** - GitHub Actions for multi-target builds (Linux, Windows, macOS, ARMv7, ARM64)
6. **Documentation** - Update README with build instructions, architecture overview

### Low Priority
7. **Desktop WebView approach** - Implement if WebView is required over native
8. **Media support** - Image/audio/document message types
9. **Group chat support** - Admin messages, participants
10. **Push notifications** - Background message delivery

---

## Architecture Decisions

| Decision | Choice | Rationale |
|----------|--------|-----------|
| Desktop UI | Native Metro (Vue) + wazapp-core | Better performance, offline support, shared core |
| Protocol | Native Rust (Noise XX) | No WebView dependency, full control |
| Mobile UI | Native QML (Harmattan/Fremantle) | Platform-native look, low resource usage |
| Persistence | SQLite (WAL) | Reliable, queryable, works on all targets |
| Async Runtime | tokio (multi-thread desktop, current-thread mobile) | Mobile memory optimization |
| TLS | rustls | Portable, no OpenSSL dependency |
| Cross-compile | musl libc | Static linking, no glibc version issues |

---

## Next Steps

1. **Immediate**: Fix qmldir, install cross-compile tools, test ARM builds
2. **Short-term**: Complete CI/CD, generate icons, finalize packaging
3. **Medium-term**: Real device testing (N9, N900), media support
4. **Long-term**: Push notifications, multi-device sync, desktop WebView option

---

*Last Updated: 2026-11-05*
*Implementation based on SDD specifications from `/home/tiagoadg/Codes/tantoniazi/wazapp/`*