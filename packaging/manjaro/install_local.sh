#!/bin/bash
# Local install script for Manjaro/Arch
# Usage: sudo ./install_local.sh [--dev]

set -e

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ROOT="$(dirname "$SCRIPT_DIR")"
BUILD_DIR="$PROJECT_ROOT/wazapp-core/target/release"
DEV_MODE=false

# Parse arguments
for arg in "$@"; do
    case $arg in
        --dev)
            DEV_MODE=true
            shift
            ;;
    esac
done

echo "=== WazApp Core Local Installer ==="
echo "Project root: $PROJECT_ROOT"
echo "Build dir: $BUILD_DIR"
echo "Dev mode: $DEV_MODE"
echo ""

# Check if built
if [ ! -f "$BUILD_DIR/libwazapp_core.so" ]; then
    echo "Building wazapp-core..."
    cd "$PROJECT_ROOT/wazapp-core"
    cargo build --release
fi

# Install library
echo "Installing library..."
sudo install -Dm755 "$BUILD_DIR/libwazapp_core.so" /usr/lib/libwazapp_core.so
sudo install -Dm644 "$BUILD_DIR/libwazapp_core.a" /usr/lib/libwazapp_core.a
sudo install -Dm644 "$PROJECT_ROOT/wazapp-core/include/wazapp_core.h" /usr/include/wazapp_core.h

# Install pkg-config
sudo tee /usr/lib/pkgconfig/wazapp-core.pc > /dev/null <<EOF
prefix=/usr
exec_prefix=\${prefix}
libdir=\${exec_prefix}/lib
includedir=\${prefix}/include

Name: wazapp-core
Description: WazApp Core - WhatsApp Web linked device protocol
Version: 0.1.0
Libs: -L\${libdir} -lwazapp_core
Cflags: -I\${includedir}
EOF

# Update ldconfig
sudo ldconfig

# Build and install QML plugin if Qt5 is available
if pkg-config --exists Qt5Core Qt5Declarative; then
    echo "Building QML plugin..."
    cd "$PROJECT_ROOT/src/wazapp-core-plugin"
    qmake wazappcoreplugin.pro
    make -j$(nproc)
    
    echo "Installing QML plugin..."
    sudo install -Dm755 libwazappcoreplugin.so /usr/lib/qt5/plugins/wazapp/libwazappcoreplugin.so
    sudo install -Dm644 qmldir /usr/lib/qt5/plugins/wazapp/qmldir
else
    echo "Qt5 not found, skipping QML plugin"
fi

# Install desktop entry for testing
if [ "$DEV_MODE" = true ]; then
    echo "Installing development files..."
    sudo install -Dm644 "$PROJECT_ROOT/COPYING" /usr/share/licenses/wazapp-core/COPYING
    sudo install -Dm644 "$PROJECT_ROOT/README.md" /usr/share/doc/wazapp-core/README.md
    
    # Create a simple test binary
    cat > /tmp/test_wazapp.c <<'EOF'
#include <stdio.h>
#include <wazapp_core.h>

void event_callback(uint32_t event_type, const char* payload) {
    printf("Event: %u, Payload: %s\n", event_type, payload ? payload : "(null)");
}

int main() {
    printf("Testing wazapp-core...\n");
    printf("Version: %s\n", wz_version());
    
    int ret = wz_init();
    if (ret != 0) {
        printf("Init failed: %d\n", ret);
        return 1;
    }
    printf("Init OK\n");
    
    int session = wz_start(event_callback, "WazApp Test");
    if (session < 0) {
        printf("Start failed: %d\n", session);
        wz_shutdown();
        return 1;
    }
    printf("Session started: %d\n", session);
    
    // Wait a bit for events
    sleep(5);
    
    wz_stop(session);
    wz_shutdown();
    printf("Done\n");
    return 0;
}
EOF
    
    gcc /tmp/test_wazapp.c -o /tmp/test_wazapp -lwazapp_core
    echo "Test binary created at /tmp/test_wazapp"
    echo "Run with: /tmp/test_wazapp"
fi

echo ""
echo "=== Installation Complete ==="
echo ""
echo "Library installed to: /usr/lib/libwazapp_core.so"
echo "Headers installed to: /usr/include/wazapp_core.h"
echo "Pkg-config: pkg-config --cflags --libs wazapp-core"
echo ""
echo "To test: /tmp/test_wazapp (if --dev used)"
echo "To use in QML: import WazAppCore 1.0"