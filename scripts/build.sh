#!/usr/bin/env bash
# Build Ledge.app (Apple Silicon).
#   ./scripts/build.sh            → build/Ledge.app
#   ./scripts/build.sh --install  → also copy to /Applications and open it
#   ./scripts/build.sh --test     → build, then run the self test inside the bundle
#
# Signs with LEDGE_SIGN_IDENTITY when set, otherwise an Apple Development or
# Developer ID identity from the keychain, otherwise ad hoc.
set -euo pipefail
cd "$(dirname "$0")/.."

swift build -c release --arch arm64
BIN="$(swift build -c release --arch arm64 --show-bin-path)/Ledge"

APP="build/Ledge.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Ledge"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp -R Resources/*.lproj "$APP/Contents/Resources/"

if [ ! -f Resources/AppIcon.icns ]; then
  TMP="$(mktemp -d)"
  swift scripts/make-icon.swift "$TMP" >/dev/null
  iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
  rm -rf "$TMP"
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

IDENTITY="${LEDGE_SIGN_IDENTITY:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null |
    awk -F'"' '/Developer ID Application|Apple Development/{print $2; exit}')"
fi
IDENTITY="${IDENTITY:--}"
codesign --force --options runtime --entitlements Resources/Ledge.entitlements --sign "$IDENTITY" "$APP"
codesign --verify --strict "$APP"
echo "Built $APP (signed with: ${IDENTITY/-/ad hoc})"

case "${1:-}" in
  --install)
    pkill -x Ledge 2>/dev/null || true
    rm -rf /Applications/Ledge.app
    cp -R "$APP" /Applications/Ledge.app
    open /Applications/Ledge.app
    echo "Installed /Applications/Ledge.app"
    ;;
  --test)
    "$APP/Contents/MacOS/Ledge" --selftest
    ;;
esac
