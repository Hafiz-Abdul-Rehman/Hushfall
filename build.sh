#!/bin/bash
# Builds Hushfall.app, signs it for this Mac and installs it in ~/Applications.
#   ./build.sh              build, install and launch
#   ./build.sh --no-install only build into build/Hushfall.app
#   ./build.sh --universal  build for Apple silicon and Intel
set -euo pipefail
cd "$(dirname "$0")"

APP=Hushfall
BUILD=build
BUNDLE="$BUILD/$APP.app"
INSTALL_DIR="${INSTALL_DIR:-$HOME/Applications}"
MIN_MACOS=14.0
ARCHS="$(uname -m)"
for a in "$@"; do [[ "$a" == "--universal" ]] && ARCHS="arm64 x86_64"; done

rm -rf "$BUNDLE"
mkdir -p "$BUNDLE/Contents/MacOS" "$BUNDLE/Contents/Resources"

BINS=()
for arch in $ARCHS; do
    echo "→ Compiling $arch"
    swiftc -O -swift-version 5 -target "$arch-apple-macos$MIN_MACOS" Sources/*.swift -o "$BUILD/$APP-$arch"
    BINS+=("$BUILD/$APP-$arch")
done
lipo -create "${BINS[@]}" -output "$BUNDLE/Contents/MacOS/$APP"
rm -f "${BINS[@]}"
cp Resources/Info.plist "$BUNDLE/Contents/Info.plist"
cp Resources/Sounds/*.m4a Resources/Fonts/SourGummy.ttf "$BUNDLE/Contents/Resources/"
cp Resources/Fonts/OFL.txt "$BUNDLE/Contents/Resources/SourGummy-OFL.txt"

# Assets.car is the layered icon for macOS 26 and later, the icns is for older ones.
# Both come from Resources/Icon/AppIcon.icon (Icon Composer).
cp Resources/Icon/AppIcon.icns Resources/Icon/Assets.car "$BUNDLE/Contents/Resources/"

echo "→ Signing for this Mac"
# a fixed designated requirement keeps macOS permissions (Accessibility) across rebuilds
codesign --force --sign - --requirements '=designated => identifier "com.hushfall.app"' "$BUNDLE"

if [[ " $* " == *" --no-install "* ]]; then echo "✓ $BUNDLE"; exit 0; fi

echo "→ Installing to $INSTALL_DIR"
pkill -x "$APP" 2>/dev/null || true
sleep 0.5
mkdir -p "$INSTALL_DIR"
rm -rf "${INSTALL_DIR:?}/$APP.app"
ditto "$BUNDLE" "$INSTALL_DIR/$APP.app"
open "$INSTALL_DIR/$APP.app"
echo "✓ $INSTALL_DIR/$APP.app"
