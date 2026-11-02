# WazAppCore QML Plugin

Qt/QML plugin that wraps the `wazapp-core` Rust library via FFI for Harmattan (Nokia N9).

## Structure

```
wazappcoreplugin/
├── wazappcoreplugin.pro      # QMake project
├── wazappcoreplugin.json     # Plugin metadata
├── wazappcoreplugin.h/.cpp   # Plugin entry point
├── wazappcore.h/.cpp         # QML-exposed C++ wrapper
├── qmldir                    # QML module definition
└── README.md                 # This file
```

## Building

### Host (x86_64) - for development
```bash
cd src/wazapp-core-plugin
qmake wazappcoreplugin.pro
make -j$(nproc)
```

### Cross-compile for Harmattan (ARMv7)
```bash
# Requires arm-linux-musleabihf-gcc
./scripts/build_harmattan.sh
```

Or manually:
```bash
# Set up cross-compilation environment
export CC=arm-linux-musleabihf-gcc
export CXX=arm-linux-musleabihf-g++
export QMAKE_CC=arm-linux-musleabihf-gcc
export QMAKE_CXX=arm-linux-musleabihf-g++
export QMAKE_LINK=arm-linux-musleabihf-g++

# Build wazapp-core first
cd ../../wazapp-core
cargo build --target armv7-unknown-linux-musleabihf --release

# Build plugin
cd ../src/wazapp-core-plugin
qmake wazappcoreplugin.pro -spec linux-arm-gnueabi-g++
make -j$(nproc)
```

## Deployment to N9

1. **Copy Rust library:**
   ```bash
   scp wazapp-core/target/armv7-unknown-linux-musleabihf/release/libwazapp_core.so root@n9:/usr/lib/
   ```

2. **Copy QML plugin:**
   ```bash
   scp src/wazapp-core-plugin/libwazappcoreplugin.so root@n9:/usr/lib/qt4/plugins/wazapp/
   scp src/wazapp-core-plugin/qmldir root@n9:/usr/lib/qt4/plugins/wazapp/
   ```

3. **Update QML imports:**
   ```qml
   import WazAppCore 1.0
   
   WazAppCore {
       id: wazappCore
       onQrCodeReceived: { /* show QR */ }
       onConnected: { /* switch to chat */ }
       onMessageReceived: { /* handle message */ }
   }
   ```

## API

### WazAppCore (QML Type)

**Properties:**
- `initialized` (bool) - Whether library is initialized
- `version` (string) - Library version

**Methods:**
- `startSession(callback, deviceName)` → `sessionId` (int)
  - `callback`: JS function(eventType, payload)
  - Returns session ID (>=0) or negative error code
- `sendMessage(sessionId, jid, text)` → bool
- `stopSession(sessionId)` → bool
- `shutdown()` - Clean up library

**Signals:**
- `qrCodeReceived(base64Png)` - QR code for pairing
- `connected(sessionId)` - Successfully paired
- `messageReceived(sessionId, jid, text, timestamp)` - New message
- `error(sessionId, error)` - Error occurred
- `sessionClosed(sessionId)` - Session ended

**Event Types (enum):**
- `QrCode` = 1
- `Connected` = 2
- `Message` = 3
- `Error` = 4
- `Closed` = 5

## Integration with Existing QML

Replace the old Python/Yowsup backend (`actor` in main.qml) with `WazAppCore`:

```qml
// Old (Python/Yowsup)
actor.registerAccount(cc, number)

// New (Rust core)
wazappCore.startSession(callback, "WazApp N9")
// QR code shown via onQrCodeReceived signal
// Connection confirmed via onConnected signal
```

## Troubleshooting

### Library not found
```bash
# On device, verify library loads
ldd /usr/lib/libwazapp_core.so
```

### Plugin not loading
```bash
# Check plugin path
export QT_DEBUG_PLUGINS=1
# Run app and check for "WazAppCore" plugin loading
```

### QR code not appearing
- Verify `wz_start` is called after `wz_init`
- Check callback is properly registered
- Ensure WebSocket connection reaches `web.whatsapp.com`