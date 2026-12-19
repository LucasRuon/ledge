#!/usr/bin/env bash
# Build the release disk image: Ledge.app, an Applications shortcut and a bilingual read-me.
#   ./scripts/make-dmg.sh        → build/Ledge-<version>.dmg and build/Ledge-<version>.dmg.sha256
#   ./scripts/make-dmg.sh --test → same, for pull request checks: any signature (ad hoc without the certificate)
# Releases always sign with the app's own "Ledge" certificate (see scripts/make-signing-cert.sh).
set -euo pipefail
cd "$(dirname "$0")/.."

case "${1:-}" in
  "") ./scripts/build.sh --release ;;
  --test) ./scripts/build.sh ;;
  *) echo "usage: scripts/make-dmg.sh [--test]" >&2; exit 2 ;;
esac

APP="build/Ledge.app"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
DMG="build/Ledge-$VERSION.dmg"
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT

cp -R "$APP" "$STAGE/Ledge.app"
ln -s /Applications "$STAGE/Applications"
cp "scripts/dmg/Read Me - Leia-me.txt" "$STAGE/"
cp Resources/AppIcon.icns "$STAGE/.VolumeIcon.icns"
SetFile -a C "$STAGE" 2>/dev/null || true # use the custom volume icon when Xcode tools are present

rm -f "$DMG" "$DMG.sha256"
hdiutil create -volname "Ledge" -srcfolder "$STAGE" -fs HFS+ -format UDZO -imagekey zlib-level=9 -ov "$DMG" >/dev/null
hdiutil verify "$DMG" >/dev/null
(cd build && shasum -a 256 "$(basename "$DMG")" > "$(basename "$DMG").sha256")
echo "Created $DMG"
cat "$DMG.sha256"
