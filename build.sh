#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

APP="RokidCast.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

swiftc -O -swift-version 5 \
    -framework Cocoa -framework AVFoundation -framework CoreGraphics \
    -framework Metal -framework MetalKit -framework CoreML -framework CoreVideo -framework Carbon \
    Sources/RokidCast/*.swift \
    -o "$APP/Contents/MacOS/RokidCast"

# USB vendor-control helper for 2D/3D switching
clang -O2 -o "$APP/Contents/Resources/rokid3d" Sources/RokidCast/rokid3d.c \
    -framework IOKit -framework CoreFoundation

cp Info.plist "$APP/Contents/Info.plist"
if [ -f "Resources/AppIcon.icns" ]; then
    cp "Resources/AppIcon.icns" "$APP/Contents/Resources/"
fi
if [ -d "Resources/DepthAnythingV2Small.mlmodelc" ]; then
    cp -R Resources/DepthAnythingV2Small.mlmodelc "$APP/Contents/Resources/"
else
    echo "warning: depth model missing; depth/screen modes will stay 2D"
    echo "         run ./scripts/fetch-depth-model.sh to enable them"
fi
codesign --force --sign - "$APP/Contents/Resources/rokid3d" >/dev/null 2>&1 || true
codesign --force --sign - "$APP" >/dev/null 2>&1 || true

echo "built: $PWD/$APP"
