#!/bin/bash
# Build script for WazApp Harmattan (N9) ARMv7
# Run this on a machine with arm-linux-gnueabihf cross-compiler installed

set -e

echo "=== Building WazApp for Harmattan (ARMv7) ==="

# Check for cross-compiler
if ! command -v arm-linux-gnueabihf-gcc &> /dev/null; then
    echo "ERROR: arm-linux-gnueabihf-gcc not found"
    echo "Install with: sudo apt install gcc-arm-linux-gnueabihf g++-arm-linux-gnueabihf"
    echo "             libc6-dev-armhf-cross libstdc++6-armhf-cross"
    echo "             qt4-qmake-arm-linux-gnueabihf qt4-dev-tools-arm-linux-gnueabihf"
    exit 1
fi

# Add Rust target
echo "Adding Rust target..."
rustup target add armv7-unknown-linux-gnueabihf

# Set environment variables for cross-compilation
export CC_armv7_unknown_linux_gnueabihf=arm-linux-gnueabihf-gcc
export CXX_armv7_unknown_linux_gnueabihf=arm-linux-gnueabihf-g++
export CARGO_TARGET_ARMV7_UNKNOWN_LINUX_GNUEABIHF_LINKER=arm-linux-gnueabihf-gcc
export PKG_CONFIG_ALLOW_CROSS=1
export PKG_CONFIG_SYSROOT_DIR=/usr/arm-linux-gnueabihf
export PKG_CONFIG_PATH=/usr/arm-linux-gnueabihf/usr/lib/pkgconfig:/usr/arm-linux-gnueabihf/usr/share/pkgconfig

PROJECT_ROOT="$(dirname "$0")/.."
CORE_DIR="$PROJECT_ROOT/wazapp-core"
PLUGIN_DIR="$PROJECT_ROOT/src/wazapp-core-plugin"
APP_DIR="$PROJECT_ROOT/src/accounts/qml/wazapp"
OUT_DIR="$PROJECT_ROOT/dist/harmattan"
PACKAGE_DIR="$PROJECT_ROOT/dist/harmattan-package"

echo ""
echo "=== 1. Building wazapp-core for ARMv7 ==="
cd "$CORE_DIR"
cargo build --target armv7-unknown-linux-gnueabihf --release

echo ""
echo "=== 2. Building QML plugin for ARMv7 ==="
cd "$PLUGIN_DIR"

# Create ARM qmake spec
cat > arm-gnueabihf.conf << EOF
include(../../../mkspecs/linux-g++/qmake.conf)

QMAKE_CC = arm-linux-gnueabihf-gcc
QMAKE_CXX = arm-linux-gnueabihf-g++
QMAKE_LINK = arm-linux-gnueabihf-g++
QMAKE_LINK_C = arm-linux-gnueabihf-gcc
QMAKE_LINK_C_SHLIB = arm-linux-gnueabihf-gcc
QMAKE_AR = arm-linux-gnueabihf-ar cqs
QMAKE_OBJCOPY = arm-linux-gnueabihf-objcopy
QMAKE_STRIP = arm-linux-gnueabihf-strip

QMAKE_CFLAGS = -march=armv7-a -mfpu=vfpv3-d16 -mfloat-abi=hard -mthumb
QMAKE_CXXFLAGS = -march=armv7-a -mfpu=vfpv3-d16 -mfloat=abi=hard -mthumb
QMAKE_LFLAGS = -Wl,-O1 -Wl,--as-needed

QMAKE_INCDIR_QT = /usr/arm-linux-gnueabihf/include/qt4
QMAKE_LIBDIR_QT = /usr/arm-linux-gnueabihf/lib

QMAKE_INCDIR += /usr/arm-linux-gnueabihf/include
QMAKE_LIBDIR += /usr/arm-linux-gnueabihf/lib
EOF

QMAKESPEC="$PWD/arm-gnueabihf.conf" qmake wazappcoreplugin.pro
make -j$(nproc)

echo ""
echo "=== 3. Copying artifacts ==="
mkdir -p "$OUT_DIR/usr/lib"
mkdir -p "$OUT_DIR/usr/lib/qt4/plugins/wazapp"
mkdir -p "$OUT_DIR/usr/share/wazapp/qml"
mkdir -p "$OUT_DIR/usr/share/wazapp/images"

# Copy Rust library
cp "$CORE_DIR/target/armv7-unknown-linux-gnueabihf/release/libwazapp_core.so" "$OUT_DIR/usr/lib/"
cp "$CORE_DIR/include/wazapp_core.h" "$OUT_DIR/usr/include/"

# Copy QML plugin
cp "$PLUGIN_DIR/libwazappcoreplugin.so" "$OUT_DIR/usr/lib/qt4/plugins/wazapp/"
cp "$PLUGIN_DIR/qmldir" "$OUT_DIR/usr/lib/qt4/plugins/wazapp/"

# Copy QML app
cp -r "$APP_DIR"/* "$OUT_DIR/usr/share/wazapp/qml/"

# Copy icons
mkdir -p "$OUT_DIR/usr/share/icons/hicolor/256x256/apps"
cp "$PROJECT_ROOT/src/accounts/qml/wazapp/images/wazapp-logo.png" "$OUT_DIR/usr/share/icons/hicolor/256x256/apps/wazapp.png"
cp "$PROJECT_ROOT/src/accounts/qml/wazapp/images/wazapp-logo.png" "$OUT_DIR/usr/share/pixmaps/wazapp.png"

echo ""
echo "=== 4. Creating .deb package ==="
cd "$PROJECT_ROOT"

# Create package structure
mkdir -p "$PACKAGE_DIR/DEBIAN"
mkdir -p "$PACKAGE_DIR/usr/lib"
mkdir -p "$PACKAGE_DIR/usr/lib/qt4/plugins/wazapp"
mkdir -p "$PACKAGE_DIR/usr/share/wazapp/qml"
mkdir -p "$PACKAGE_DIR/usr/share/wazapp/images"
mkdir -p "$PACKAGE_DIR/usr/share/applications"
mkdir -p "$PACKAGE_DIR/usr/share/icons/hicolor/256x256/apps"
mkdir -p "$PACKAGE_DIR/usr/share/pixmaps"

# Copy files to package
cp -r "$OUT_DIR/usr/lib/"* "$PACKAGE_DIR/usr/lib/"
cp -r "$OUT_DIR/usr/lib/qt4/plugins/wazapp/"* "$PACKAGE_DIR/usr/lib/qt4/plugins/wazapp/"
cp -r "$OUT_DIR/usr/share/wazapp/qml/"* "$PACKAGE_DIR/usr/share/wazapp/qml/"
cp -r "$OUT_DIR/usr/share/icons/"* "$PACKAGE_DIR/usr/share/icons/"
cp -r "$OUT_DIR/usr/share/pixmaps/"* "$PACKAGE_DIR/usr/share/pixmaps/"

# Create desktop entry
cat > "$PACKAGE_DIR/usr/share/applications/wazapp.desktop" << EOF
[Desktop Entry]
Type=Application
Name=WazApp
GenericName=WhatsApp Client
Comment=WhatsApp client for Nokia N9
Exec=/usr/bin/qmlscene /usr/share/wazapp/qml/main.qml
Icon=wazapp
Terminal=false
Type=Application
Categories=Network;InstantMessaging;
X-Maemo-Service=wazapp
EOF

# Create DEBIAN/control
cat > "$PACKAGE_DIR/DEBIAN/control" << EOF
Package: wazapp
Version: 0.1.0
Architecture: armel
Maintainer: WazApp Team <tarek@wazapp.im>
Depends: libc6 (>= 2.11), libstdc++6 (>= 4.5), libqt4-declarative (>= 4.7), libqt4-network (>= 4.7), libqtcore4 (>= 4.7), libqtgui4 (>= 4.7), libsqlite3-0, libssl1.0.0, qmlscene
Section: network
Priority: optional
Description: WazApp - WhatsApp client for Nokia N9
 Unofficial WhatsApp client for MeeGo Harmattan (Nokia N9).
 Implements WhatsApp Web Linked Device protocol via Rust core.
 Features: QR pairing, messaging, media, groups, notifications.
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

# Build .deb package
dpkg-deb --build "$PACKAGE_DIR" "$PROJECT_ROOT/dist/wazapp_0.1.0_armel.deb"

echo ""
echo "=== Build Complete ==="
echo "Artifacts:"
ls -la "$CORE_DIR/target/armv7-unknown-linux-gnueabihf/release/libwazapp_core.so"
ls -la "$PLUGIN_DIR/libwazappcoreplugin.so"
ls -la "$PROJECT_ROOT/dist/wazapp_0.1.0_armel.deb"
echo ""
echo "=== Deploy to N9 ==="
echo "scp $PROJECT_ROOT/dist/wazapp_0.1.0_armel.deb root@n9:/tmp/"
echo "ssh root@n9 'dpkg -i /tmp/wazapp_0.1.0_armel.deb'"
echo ""
echo "Launch on N9:"
echo "ssh root@n9 'qmlscene /usr/share/wazapp/qml/main.qml'"