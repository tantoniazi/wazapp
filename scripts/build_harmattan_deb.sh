#!/bin/bash
# Build wazapp-core for Harmattan (ARMv7) and create .deb package
# Run this on a machine with arm-linux-musleabihf-gcc installed

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")/.."
CORE_DIR="$PROJECT_ROOT/wazapp-core"
PLUGIN_DIR="$PROJECT_ROOT/src/wazapp-core-plugin"
BUILD_DIR="$SCRIPT_DIR/build"
PACKAGE_DIR="$SCRIPT_DIR/package"

VERSION="0.1.0"
ARCH="armhf"
PACKAGE_NAME="wazapp-core"

echo "=== Building WazApp Core for Harmattan (ARMv7) ==="
echo "Project: $PROJECT_ROOT"
echo "Version: $VERSION"
echo "Arch: $ARCH"
echo ""

# Check for cross-compiler
if ! command -v arm-linux-musleabihf-gcc &> /dev/null; then
    echo "ERROR: arm-linux-musleabihf-gcc not found"
    echo "Install with: sudo apt install gcc-arm-linux-musleabihf musl-dev-armhf-cross"
    exit 1
fi

# Add Rust target
echo "Adding Rust target..."
rustup target add armv7-unknown-linux-musleabihf

# Clean previous builds
rm -rf "$BUILD_DIR" "$PACKAGE_DIR"
mkdir -p "$BUILD_DIR" "$PACKAGE_DIR"/{DEBIAN,usr/lib,usr/include,usr/lib/qt4/plugins/wazapp}

# Set cross-compilation environment
export CC_armv7_unknown_linux_musleabihf=arm-linux-musleabihf-gcc
export CARGO_TARGET_ARMV7_UNKNOWN_LINUX_MUSLEABIHF_LINKER=arm-linux-musleabihf-gcc
export CARGO_TARGET_ARMV7_UNKNOWN_LINUX_MUSLEABIHF_RUNNER="qemu-arm-static"
export PKG_CONFIG_ALLOW_CROSS=1
export PKG_CONFIG_SYSROOT_DIR="/usr/arm-linux-musleabihf"

echo "Building wazapp-core for ARMv7..."
cd "$CORE_DIR"
cargo build --target armv7-unknown-linux-musleabihf --release

# Copy library
cp "target/armv7-unknown-linux-musleabihf/release/libwazapp_core.so" "$PACKAGE_DIR/usr/lib/"
cp "target/armv7-unknown-linux-musleabihf/release/libwazapp_core.a" "$PACKAGE_DIR/usr/lib/"
cp "include/wazapp_core.h" "$PACKAGE_DIR/usr/include/"

# Build QML plugin for ARM
echo "Building QML plugin for ARM..."
cd "$PLUGIN_DIR"

# Create qmake spec for ARM cross-compilation
cat > arm-musleabihf.conf << EOF
include(../../../mkspecs/linux-g++/qmake.conf)

QMAKE_CC = arm-linux-musleabihf-gcc
QMAKE_CXX = arm-linux-musleabihf-g++
QMAKE_LINK = arm-linux-musleabihf-g++
QMAKE_LINK_C = arm-linux-musleabihf-gcc
QMAKE_LINK_C_SHLIB = arm-linux-musleabihf-gcc
QMAKE_AR = arm-linux-musleabihf-ar cqs
QMAKE_OBJCOPY = arm-linux-musleabihf-objcopy
QMAKE_STRIP = arm-linux-musleabihf-strip

QMAKE_CFLAGS = -march=armv7-a -mfpu=vfpv3-d16 -mfloat-abi=hard -mthumb
QMAKE_CXXFLAGS = -march=armv7-a -mfpu=vfpv3-d16 -mfloat-abi=hard -mthumb
QMAKE_LFLAGS = -Wl,-O1 -Wl,--as-needed

QMAKE_INCDIR_QT = /usr/arm-linux-musleabihf/include/qt4
QMAKE_LIBDIR_QT = /usr/arm-linux-musleabihf/lib

QMAKE_INCDIR += /usr/arm-linux-musleabihf/include
QMAKE_LIBDIR += /usr/arm-linux-musleabihf/lib
EOF

# Build plugin with cross-compilation
QMAKESPEC="$PWD/arm-musleabihf.conf" qmake wazappcoreplugin.pro
make -j$(nproc)

# Copy plugin
cp libwazappcoreplugin.so "$PACKAGE_DIR/usr/lib/qt4/plugins/wazapp/"
cp qmldir "$PACKAGE_DIR/usr/lib/qt4/plugins/wazapp/"

# Create DEBIAN/control
cat > "$PACKAGE_DIR/DEBIAN/control" << EOF
Package: $PACKAGE_NAME
Version: $VERSION
Architecture: $ARCH
Maintainer: WazApp Team <tarek@wazapp.im>
Depends: libc6 (>= 2.13), libstdc++6 (>= 4.6), libsqlite3-0, libssl1.0.0
Section: libs
Priority: optional
Description: WazApp Core - WhatsApp Web linked device protocol
 Shared Rust core for WhatsApp Web linked device protocol (Noise XX, QR pairing, E2E messaging).
 Provides C ABI for Qt/QML integration on Harmattan (Nokia N9).
EOF

# Create DEBIAN/postinst
cat > "$PACKAGE_DIR/DEBIAN/postinst" << 'EOF'
#!/bin/sh
set -e

# Update ldconfig
ldconfig

# Register QML plugin
if [ -x /usr/bin/qmlplugindump ]; then
    qmlplugindump WazAppCore 1.0 /usr/lib/qt4/plugins/wazapp 2>/dev/null || true
fi

echo "WazApp Core installed successfully"
echo "Import in QML: import WazAppCore 1.0"
EOF

chmod 755 "$PACKAGE_DIR/DEBIAN/postinst"

# Create DEBIAN/prerm
cat > "$PACKAGE_DIR/DEBIAN/prerm" << 'EOF'
#!/bin/sh
set -e

# Cleanup if needed
echo "Removing WazApp Core"
EOF

chmod 755 "$PACKAGE_DIR/DEBIAN/prerm"

# Create conffiles (empty)
touch "$PACKAGE_DIR/DEBIAN/conffiles"

# Build .deb package
echo "Building .deb package..."
cd "$SCRIPT_DIR"
dpkg-deb --build "$PACKAGE_DIR" "${PACKAGE_NAME}_${VERSION}_${ARCH}.deb"

echo ""
echo "=== Build Complete ==="
echo "Package: ${PACKAGE_NAME}_${VERSION}_${ARCH}.deb"
echo ""
echo "To install on N9:"
echo "  scp ${PACKAGE_NAME}_${VERSION}_${ARCH}.deb root@n9:/tmp/"
echo "  ssh root@n9 'dpkg -i /tmp/${PACKAGE_NAME}_${VERSION}_${ARCH}.deb'"
echo ""
echo "To test QML import on device:"
echo "  import WazAppCore 1.0"
echo "  WazAppCore { onQrCodeReceived: { ... } }"