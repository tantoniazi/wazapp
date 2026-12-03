#!/bin/bash
# Build example program

set -e

EXAMPLE_DIR="$(dirname "$0")"
BUILD_DIR="$EXAMPLE_DIR/../../wazapp-core/target/release"

echo "Building example..."

# Check if library is built
if [ ! -f "$BUILD_DIR/libwazapp_core.so" ]; then
    echo "Library not found. Building wazapp-core..."
    cd "$EXAMPLE_DIR/../../wazapp-core"
    cargo build --release
fi

# Compile example
gcc "$EXAMPLE_DIR/example.c" \
    -I "$BUILD_DIR/build/wazapp-core-"*/out \
    -L "$BUILD_DIR" \
    -lwazapp_core \
    -Wl,-rpath,"$BUILD_DIR" \
    -o "$EXAMPLE_DIR/example"

echo "Done! Run with:"
echo "  LD_LIBRARY_PATH=$BUILD_DIR $EXAMPLE_DIR/example"