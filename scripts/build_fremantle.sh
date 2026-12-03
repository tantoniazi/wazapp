#!/bin/bash
# Build script for WazApp Fremantle (N900) ARM
# Run this on a machine with arm-linux-gnueabi cross-compiler installed

set -e

echo "=== Building WazApp for Fremantle (N900) ==="

# Check for cross-compiler
if ! command -v arm-linux-gnueabi-gcc &> /dev/null; then
    echo "ERROR: arm-linux-gnueabi-gcc not found"
    echo "Install with: sudo apt install gcc-arm-linux-gnueabi g++-arm-linux-gnueabi"
    echo "             libc6-dev-armel-cross libstdc++6-armel-cross"
    echo "             qt4-qmake-arm-linux-gnueabi qt4-dev-tools-arm-linux-gnueabi"
    echo "   OR use Scratchbox2 (recommended): sudo apt install scratchbox2 qemu-user-static"
    exit 1
fi

# Add Rust targets (ARMv6 soft-float for N900, ARMv7 hard-float as fallback)
echo "Adding Rust targets..."
rustup target add arm-unknown-linux-musleabi
rustup target add armv7-unknown-linux-musleabihf

# Set environment variables for cross-compilation
export CC_arm_unknown_linux_musleabi=arm-linux-musleabi-gcc
export CXX_arm_unknown_linux_musleabi=arm-linux-musleabi-g++
export CARGO_TARGET_ARM_UNKNOWN_LINUX_MUSLEABI_LINKER=arm-linux-musleabi-gcc
export CARGO_TARGET_ARMV7_UNKNOWN_LINUX_MUSLEABIHF_LINKER=arm-linux-musleabihf-gcc
export PKG_CONFIG_ALLOW_CROSS=1
export PKG_CONFIG_SYSROOT_DIR=/usr/arm-linux-gnueabi
export PKG_CONFIG_PATH=/usr/arm-linux-gnueabi/usr/lib/pkgconfig:/usr/arm-linux-gnueabi/usr/share/pkgconfig

# Qt 4.6 mkspec for ARM
export QMAKESPEC=/usr/share/qt4/mkspecs/linux-arm-gnueabi-g++

PROJECT_ROOT="$(dirname "$0")/.."
CORE_DIR="$PROJECT_ROOT/wazapp-core"
PLUGIN_DIR="$PROJECT_ROOT/src/wazapp-core-plugin"
APP_DIR="$PROJECT_ROOT/src/accounts/qml/wazapp-fremantle"
OUT_DIR="$PROJECT_ROOT/dist/fremantle"
PACKAGE_DIR="$PROJECT_ROOT/dist/fremantle-package"

echo ""
echo "=== 1. Building wazapp-core for ARM (musl) ==="
cd "$CORE_DIR"
# Try ARMv7 first (better performance), fallback to ARMv6
if cargo build --target armv7-unknown-linux-musleabihf --profile fremantle 2>/dev/null; then
    CORE_TARGET="armv7-unknown-linux-musleabihf"
    echo "Built for ARMv7 (hard-float)"
else
    echo "ARMv7 build failed, trying ARMv6 (soft-float)..."
    cargo build --target arm-unknown-linux-musleabi --profile fremantle
    CORE_TARGET="arm-unknown-linux-musleabi"
    echo "Built for ARMv6 (soft-float)"
fi

echo ""
echo "=== 2. Building QML plugin for ARM (Qt 4.6) ==="
cd "$PLUGIN_DIR"

# Create Fremantle qmake config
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

INCLUDEPATH += ../../wazapp-core/include
LIBS += -L../../wazapp-core/target/\$\$CORE_TARGET/fremantle -lwazapp_core
EOF

# Replace CORE_TARGET in config
sed -i "s|\$\$CORE_TARGET|$CORE_TARGET|g" fremantle.conf

QMAKESPEC="$PWD/fremantle.conf" qmake wazappcoreplugin.pro
make -j$(nproc)

echo ""
echo "=== 3. Copying artifacts ==="
mkdir -p "$OUT_DIR/usr/lib"
mkdir -p "$OUT_DIR/usr/lib/qt4/plugins/wazapp"
mkdir -p "$OUT_DIR/usr/share/wazapp/qml"
mkdir -p "$OUT_DIR/usr/share/wazapp/images"

# Copy Rust library
cp "$CORE_DIR/target/$CORE_TARGET/fremantle/libwazapp_core.so" "$OUT_DIR/usr/lib/"
cp "$CORE_DIR/include/wazapp_core.h" "$OUT_DIR/usr/include/"

# Copy QML plugin
cp "$PLUGIN_DIR/libwazappcoreplugin.so" "$OUT_DIR/usr/lib/qt4/plugins/wazapp/"
cp "$PLUGIN_DIR/qmldir" "$OUT_DIR/usr/lib/qt4/plugins/wazapp/"

# Copy QML app
cp -r "$APP_DIR"/* "$OUT_DIR/usr/share/wazapp/qml/"

# Copy icons (use Harmattan icons for now)
cp "$PROJECT_ROOT/src/accounts/qml/wazapp/images/wazapp-logo.png" "$OUT_DIR/usr/share/icons/hicolor/256x256/apps/wazapp.png" 2>/dev/null || echo "Warning: icon not found"
cp "$PROJECT_ROOT/src/accounts/qml/wazapp/images/wazapp-logo.png" "$OUT_DIR/usr/share/pixmaps/wazapp.png" 2>/dev/null || echo "Warning: icon not found"

echo ""
echo "=== 4. Creating .deb package (Fremantle) ==="
cd "$PROJECT_ROOT"

# Create package structure
mkdir -p "$PACKAGE_DIR/DEBIAN"
mkdir -p "$PACKAGE_DIR/usr/lib"
mkdir -p "$PACKAGE_DIR/usr/lib/qt4/plugins/wazapp"
mkdir -p "$PACKAGE_DIR/usr/share/wazapp/qml"
mkdir -p "$PACKAGE_DIR/usr/share/wazapp/images"
mkdir -p "$PACKAGE_DIR/usr/share/applications"
mkdir -p "$PACKAGE_DIR/usr/share/icons/hicolor/26x26/apps"
mkdir -p "$PACKAGE_DIR/usr/share/icons/hicolor/40x40/apps"
mkdir -p "$PACKAGE_DIR/usr/share/icons/hicolor/48x48/apps"
mkdir -p "$PACKAGE_DIR/usr/share/pixmaps"

# Copy files to package
cp -r "$OUT_DIR/usr/lib/"* "$PACKAGE_DIR/usr/lib/"
cp -r "$OUT_DIR/usr/lib/qt4/plugins/wazapp/"* "$PACKAGE_DIR/usr/lib/qt4/plugins/wazapp/"
cp -r "$OUT_DIR/usr/share/wazapp/qml/"* "$PACKAGE_DIR/usr/share/wazapp/qml/"
cp -r "$OUT_DIR/usr/share/icons/"* "$PACKAGE_DIR/usr/share/icons/" 2>/dev/null || true
cp -r "$OUT_DIR/usr/share/pixmaps/"* "$PACKAGE_DIR/usr/share/pixmaps/" 2>/dev/null || true

# Create desktop entry (Fremantle)
cat > "$PACKAGE_DIR/usr/share/applications/wazapp.desktop" << EOF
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
EOF

# Create DEBIAN/control (Fremantle)
cat > "$PACKAGE_DIR/DEBIAN/control" << EOF
Package: wazapp
Version: 0.1.0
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
EOF

# Create DEBIAN/postinst
cat > "$PACKAGE_DIR/DEBIAN/postinst" << 'EOF'
#!/bin/sh
set -e

ldconfig

# Register QML plugin
if [ -x /usr/bin/qmlplugindump ]; then
    qmlplugindump WazAppCore 1.0 /usr/lib/qt4/plugins/wazapp 2>/dev/null || true
fi

# Update desktop database
if [ -x /usr/bin/update-desktop-database ]; then
    update-desktop-database /usr/share/applications 2>/dev/null || true
fi

echo "WazApp installed successfully"
echo "Launch from Applications menu or run: qmlscene /usr/share/wazapp/qml/main.qml"
EOF

chmod 755 "$PACKAGE_DIR/DEBIAN/postinst"

# Create DEBIAN/prerm
cat > "$PACKAGE_DIR/DEBIAN/prerm" << 'EOF'
#!/bin/sh
set -e
echo "Removing WazApp"
EOF

chmod 755 "$PACKAGE_DIR/DEBIAN/prerm"

# Create conffiles (empty)
touch "$PACKAGE_DIR/DEBIAN/conffiles"

# Create Aegis manifest
cat > "$PACKAGE_DIR/DEBIAN/aegis-manifest" << 'EOF'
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
EOF

# Build .deb package
dpkg-deb --build "$PACKAGE_DIR" "$PROJECT_ROOT/dist/wazapp_0.1.0_armel.deb"

echo ""
echo "=== Build Complete ==="
echo "Artifacts:"
ls -la "$CORE_DIR/target/$CORE_TARGET/fremantle/libwazapp_core.so"
ls -la "$PLUGIN_DIR/libwazappcoreplugin.so"
ls -la "$PROJECT_ROOT/dist/wazapp_0.1.0_armel.deb"
echo ""
echo "=== Deploy to N900 ==="
echo "scp $PROJECT_ROOT/dist/wazapp_0.1.0_armel.deb root@n900:/tmp/"
echo "ssh root@n900 'dpkg -i /tmp/wazapp_0.1.0_armel.deb'"
echo ""
echo "Launch on N900:"
echo "ssh root@n900 'qmlscene /usr/share/wazapp/qml/main.qml'"