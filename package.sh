#!/bin/zsh
# Builds a universal Hushfall and wraps it in the styled installer DMG (dist/Hushfall-<version>.dmg).
# Needs dmgbuild:  python3 -m venv .venv && .venv/bin/pip install dmgbuild   (or set DMGBUILD=/path/to/dmgbuild)
set -euo pipefail
cd "$(dirname "$0")"
DMGBUILD="${DMGBUILD:-.venv/bin/dmgbuild}"
VERSION=$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" Resources/Info.plist)

./build.sh --universal --no-install
echo "→ Painting the installer window"
rm -rf build/dmgart
build/Hushfall.app/Contents/MacOS/Hushfall --render-dmg-art build/dmgart
tiffutil -cathidpicheck build/dmgart/background.png build/dmgart/background@2x.png -out build/dmgart/background.tiff >/dev/null

echo "→ Building the DMG"
mkdir -p dist
OUT="dist/Hushfall-$VERSION.dmg"
rm -f "$OUT"
"$DMGBUILD" -s packaging/dmg-settings.py \
  -D app="build/Hushfall.app" -D background="build/dmgart/background.tiff" -D icon="build/Hushfall.app/Contents/Resources/AppIcon.icns" \
  "Hushfall" "$OUT" >/dev/null
echo "✓ $OUT"
