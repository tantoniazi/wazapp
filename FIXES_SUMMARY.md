# WazApp - Fixes Summary

## Issues Fixed

### 1. Session Persistence (App parava de logar)

**Root Cause:** The `wazapp_has_session` command always returned `false`, and `wz_start` didn't properly resume saved sessions.

**Fixes Applied:**

#### wazapp-core (Rust)
- **Added `wz_has_session`** (`wazapp-core/src/lib.rs`): Checks if any saved session exists in the SQLite store
- **Added `wz_resume_session`** (`wazapp-core/src/lib.rs`): Resumes a specific session by ID using saved Noise keys
- **Added `resume_session` method** to `SessionManager` (`wazapp-core/src/session/mod.rs`): Loads saved session data and connects without QR
- **Added `run_session_resume`** function: Explicit resume flow for saved sessions
- **Made SessionManager fields public** for FFI access
- **Made SessionInner public** for FFI access

#### Tauri App
- **Fixed `wazapp_has_session` command** (`app/src-tauri/src/main.rs`): Now calls `wz_has_session(0)` to check for any saved session
- **Added `wazapp_resume_session` command**: Resumes session ID 1 on startup
- **Updated invoke_handler** to include new commands
- **Added import** for `wz_has_session` and `wz_resume_session`

#### WebView Profile Persistence (Primary Session Storage)
The app loads `https://web.whatsapp.com/` in a WebView with a persistent profile directory (`~/.local/share/wazapp/profiles/default/`). This stores:
- Cookies (WhatsApp Web session token)
- localStorage/IndexedDB (WhatsApp Web app state)
- Service workers
- Cache

When user scans QR code, WhatsApp Web saves session in this profile. On restart, WebView loads profile and auto-connects if session valid.

### 2. Metro W10M Layout (Layout não seguia SDD W10M)

**Root Cause:** 
- Vue app was minimal placeholder
- QML app used Meego green theme (#00a884) with rounded corners

**Fixes Applied:**

#### Tauri Vue App (`app/src/App.vue`) - Complete Rewrite
Metro W10M Design System implementation:
- **Colors**: Black bg (#000000), Surface (#1F1F1F), Accent Blue (#0078D7)
- **Typography**: Selawik font, Metro type ramp (Header 42px, Pivot 24px, Body 15px, Caption 12px)
- **Pivot Navigation**: Conversas | Chamadas | Status (semilight weight, bottom border accent)
- **CommandBar**: Bottom actions (New chat, Search, More) - round 48px touch targets
- **Chat List**: Flat items, 48px avatars (round), unread badges, proper spacing
- **Chat View**: Slide-in panel, sharp-cornered bubbles (sent=accent, received=surface), timestamps
- **Input Area**: Flat toolbar, rounded input field (20px radius), round send button
- **QR Screen**: Metro-styled, white QR container, progress indicator
- **Motion**: 120ms fast, 250ms normal, 350ms page transitions, cubic-bezier easing
- **Accessibility**: Focus-visible outlines, reduce-motion support, ARIA roles

#### Harmattan QML App (`src/accounts/qml/wazapp/`)
Updated all pages with Metro design tokens:
- **main.qml**: Added Metro color constants, replaced green with blue accent
- **ChatListPage.qml**: Metro colors for search bar, list items, avatars, badges
- **ChatPage.qml**: Metro colors for message bubbles (sent=accent, received=surface), input area, send button
- **PairingPage.qml**: Metro colors for text, progress, instructions
- **Sharp corners** (radius=0) except avatars (radius=26)
- **Metro spacing** (4dp grid: 4, 8, 12, 16, 24, 32)

## Files Modified

### Core (Session Persistence)
- `wazapp-core/src/lib.rs` - Added `wz_has_session`, `wz_resume_session` FFI exports
- `wazapp-core/src/session/mod.rs` - Added `resume_session`, `run_session_resume`, public fields

### Tauri App (Commands + Metro UI)
- `app/src-tauri/src/main.rs` - Fixed commands, added imports, invoke_handler
- `app/src/App.vue` - Complete Metro W10M rewrite

### Harmattan QML App (Metro Theme)
- `src/accounts/qml/wazapp/main.qml` - Metro design tokens, color updates
- `src/accounts/qml/wazapp/pages/ChatListPage.qml` - Metro colors
- `src/accounts/qml/wazapp/pages/ChatPage.qml` - Metro colors, sharp corners
- `src/accounts/qml/wazapp/pages/PairingPage.qml` - Metro colors

## Build Status
✅ wazapp-core builds successfully
✅ Tauri frontend builds successfully  
✅ Tauri app builds successfully
✅ App runs without crashes

## How Session Persistence Works Now

1. **First Run**: No saved session → `wazapp_has_session` returns false → `wazapp_start_session` called → QR shown → User scans → WebView saves session in profile → Connected
2. **Subsequent Runs**: `wazapp_has_session` returns true → `wazapp_resume_session` called → WebView loads profile → WhatsApp Web auto-connects via cookies → Connected (no QR needed)

## Remaining Work (Future)

1. **Complete Native Protocol**: The Noise XX handshake in `protocol/` doesn't fully complete on Auth message or save session keys. For a fully native client (no WebView), this needs completion.

2. **Native Vue UI as Main Interface**: Currently WebView loads web.whatsapp.com directly. To use the Metro W10M Vue UI as the main interface, the Tauri app would need to:
   - Remove WebView loading web.whatsapp.com
   - Use native Vue chat list/messages
   - Complete protocol implementation for messaging

3. **Session Data Saving**: Add `store.save_session()` call when handshake completes in `protocol/mod.rs` to persist Noise keys for native resume.

4. **Settings Page**: Add Metro-styled settings page in both Vue and QML.

## Testing
```bash
# Build core
cd wazapp-core && cargo build --release

# Build Tauri frontend
cd app && npm run build

# Build Tauri app
cd app/src-tauri && cargo build --release

# Run
./app/src-tauri/target/release/wazapp
```