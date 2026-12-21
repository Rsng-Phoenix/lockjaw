#!/bin/bash
# Builds KeyLock.app into ./build.
#   ./build.sh            build only
#   ./build.sh --install  build, then copy to /Applications
#   ./build.sh --checks   build and run the logic checks only (no app)
set -euo pipefail
cd "$(dirname "$0")"

TARGET="$(uname -m)-apple-macos14.0"
FLAGS=(-O -swift-version 5 -target "$TARGET")
mkdir -p build

if [ "${1:-}" = "--checks" ]; then
    swiftc "${FLAGS[@]}" Sources/Core/*.swift tools/Checks/main.swift -o build/checks
    ./build/checks
    exit $?
fi

APP="build/KeyLock.app"
ICON="build/AppIcon.icns"

if [ ! -f "$ICON" ]; then
    mkdir -p build/AppIcon.iconset
    swift tools/MakeIcon.swift build/icon-1024.png
    for px in 16 32 128 256 512; do
        sips -z $px $px build/icon-1024.png --out "build/AppIcon.iconset/icon_${px}x${px}.png" >/dev/null
        sips -z $((px * 2)) $((px * 2)) build/icon-1024.png \
            --out "build/AppIcon.iconset/icon_${px}x${px}@2x.png" >/dev/null
    done
    iconutil -c icns build/AppIcon.iconset -o "$ICON"
fi

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc "${FLAGS[@]}" \
    -framework AppKit -framework SwiftUI -framework Carbon -framework LocalAuthentication \
    -framework OpenDirectory -framework Security \
    Sources/Core/*.swift Sources/App/*.swift Sources/App/UI/*.swift \
    -o "$APP/Contents/MacOS/KeyLock"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"
# Ad-hoc signature, but tied to the app ID instead of this exact build, so macOS keeps
# the Accessibility and Input Monitoring permissions after a rebuild.
codesign --force --sign - -r='designated => identifier "io.github.rsng-phoenix.keylock"' "$APP"
echo "Built: $APP"

if [ "${1:-}" = "--install" ]; then
    pkill -x KeyLock 2>/dev/null || true
    rm -rf /Applications/KeyLock.app
    cp -R "$APP" /Applications/
    echo "Installed: /Applications/KeyLock.app"
fi
