#!/bin/bash
# Builds Lockjaw.app (universal: Apple Silicon + Intel) and a shareable zip.
# Needs only the Xcode Command Line Tools:  xcode-select --install
#
#   ./build.sh            build/Lockjaw.app + release/Lockjaw-macOS.zip
#   ./build.sh --install  build, then copy to /Applications (use install.sh for the full install)
#   ./build.sh --checks   build and run the logic checks only (no app)
#   ./build.sh --icon     redraw the icon masters in assets/ first (after changing MakeIcon.swift)
set -euo pipefail
cd "$(dirname "$0")"

MIN_MACOS="14.0"
# Names and the app ID live in Info.plist; Config.swift and install.sh must match them
# (checked by --checks).
plist_value() { /usr/libexec/PlistBuddy -c "Print :$1" Resources/Info.plist; }
EXE="$(plist_value CFBundleExecutable)"
BUNDLE_ID="$(plist_value CFBundleIdentifier)"
APP="build/$EXE.app"
ICON="build/AppIcon.icns"
ZIP="release/$EXE-macOS.zip"
SWIFT_FLAGS=(-O -swift-version 5)

fail() { printf '\033[31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }
mkdir -p build release

if [ "${1:-}" = "--checks" ]; then
    swiftc "${SWIFT_FLAGS[@]}" -target "$(uname -m)-apple-macos$MIN_MACOS" \
        Sources/Core/*.swift tools/Checks/main.swift -o build/checks
    ./build/checks
    exit $?
fi

# Icon: the 1024 px masters are committed in assets/ (AppIcon.png = the app icon, dark;
# AppIcon-light.png = shown inside the app in light mode). They are redrawn only on
# request (--icon), so a fresh clone builds without changing tracked files.
if [ "${1:-}" = "--icon" ] || [ ! -f assets/AppIcon.png ] || [ ! -f assets/AppIcon-light.png ]; then
    mkdir -p assets
    swift tools/MakeIcon.swift assets/AppIcon.png dark
    swift tools/MakeIcon.swift assets/AppIcon-light.png light
fi
if [ ! -f "$ICON" ] || [ assets/AppIcon.png -nt "$ICON" ]; then
    mkdir -p build/AppIcon.iconset
    for px in 16 32 128 256 512; do
        sips -z $px $px assets/AppIcon.png --out "build/AppIcon.iconset/icon_${px}x${px}.png" >/dev/null
        sips -z $((px * 2)) $((px * 2)) assets/AppIcon.png \
            --out "build/AppIcon.iconset/icon_${px}x${px}@2x.png" >/dev/null
    done
    iconutil -c icns build/AppIcon.iconset -o "$ICON"
fi

mkdir -p build/obj
for ARCH in arm64 x86_64; do
    swiftc "${SWIFT_FLAGS[@]}" -target "$ARCH-apple-macos$MIN_MACOS" \
        -framework AppKit -framework SwiftUI -framework Carbon -framework LocalAuthentication \
        -framework OpenDirectory -framework Security \
        Sources/Core/*.swift Sources/App/*.swift Sources/App/UI/*.swift \
        -o "build/obj/$EXE-$ARCH" || fail "Build for $ARCH failed."
done

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
lipo -create "build/obj/$EXE-arm64" "build/obj/$EXE-x86_64" -output "$APP/Contents/MacOS/$EXE" \
    || fail "lipo failed."
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp "$ICON" "$APP/Contents/Resources/AppIcon.icns"
cp assets/AppIcon.png "$APP/Contents/Resources/AppMark-dark.png"
cp assets/AppIcon-light.png "$APP/Contents/Resources/AppMark-light.png"
# Ad-hoc signature, but tied to the app ID instead of this exact build, so macOS keeps
# the Accessibility and Input Monitoring permissions after a rebuild.
codesign --force --sign - -r="designated => identifier \"$BUNDLE_ID\"" "$APP"
echo "Built: $APP ($(lipo -archs "$APP/Contents/MacOS/$EXE"))"

rm -f "$ZIP"
ditto -c -k --keepParent "$APP" "$ZIP" || fail "Zip failed."
echo "Zip:   $ZIP"

if [ "${1:-}" = "--install" ]; then
    # Developer shortcut: stops a running copy without its password. Normal installs use
    # install.sh, which never does that.
    pkill -x "$EXE" 2>/dev/null || true
    rm -rf "/Applications/$EXE.app"
    ditto "$APP" "/Applications/$EXE.app"
    echo "Installed: /Applications/$EXE.app"
fi
