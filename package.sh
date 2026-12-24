#!/bin/zsh
# Builds a universal Hushfall and wraps it in the styled installer DMG (dist/Hushfall-<version>.dmg).
set -euo pipefail
cd "$(dirname "$0")"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)
OUT="dist/Hushfall-$VERSION.dmg"

./build.sh --universal --no-install
echo "→ Building the DMG"
/usr/bin/python3 packaging/make-dmg.py build/Hushfall.app packaging/background.tiff Resources/Icon/AppIcon.icns "$OUT"
echo "✓ $OUT"
