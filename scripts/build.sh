#!/usr/bin/env bash
# Build Ledge.app (Apple Silicon).
#   ./scripts/build.sh            → build/Ledge.app
#   ./scripts/build.sh --install  → also copy to /Applications and open it
#   ./scripts/build.sh --test     → build, then run the self test inside the bundle
#   ./scripts/build.sh --release  → require the app's own "Ledge" certificate
#   ./scripts/build.sh --print-identity [--release] → print the identity that would sign, build nothing
#
# Signing identity, in order: LEDGE_SIGN_IDENTITY ("-" for ad hoc), the self-signed
# "Ledge" certificate from scripts/make-signing-cert.sh, an Apple Development or
# Developer ID identity (local builds only), then ad hoc.
# LEDGE_SIGN_KEYCHAIN=<file> limits lookup and signing to one keychain (CI).
set -euo pipefail
cd "$(dirname "$0")/.."
MODE="${1:-}"

KEYCHAIN_ARGS=()
if [ -n "${LEDGE_SIGN_KEYCHAIN:-}" ]; then KEYCHAIN_ARGS=("$LEDGE_SIGN_KEYCHAIN"); fi

choose_identity() {
  local id ids count
  # Without -v so the self-signed "Ledge" identity is listed; sign by SHA-1.
  ids="$(security find-identity -p codesigning ${KEYCHAIN_ARGS[@]+"${KEYCHAIN_ARGS[@]}"} 2>/dev/null |
    awk -F'"' '$2 == "Ledge" && !/EXPIRED|REVOKED/ {split($1, f, " "); print f[2]}' | sort -u)"
  count="$(printf '%s' "$ids" | grep -c . || true)"
  id="$(printf '%s\n' "$ids" | head -n 1)"
  if [ "$MODE" = "--release" ]; then
    # Releases: only a "Ledge" certificate, even when LEDGE_SIGN_IDENTITY says otherwise.
    if [ "$count" -eq 0 ]; then
      echo "ERROR: releases must be signed with the \"Ledge\" certificate. Run scripts/make-signing-cert.sh." >&2
      exit 1
    fi
    if [ -n "${LEDGE_SIGN_IDENTITY:-}" ]; then
      if printf '%s\n' "$ids" | grep -Fqix -- "$LEDGE_SIGN_IDENTITY"; then
        echo "$LEDGE_SIGN_IDENTITY" | tr 'a-f' 'A-F'; return
      fi
      echo "ERROR: LEDGE_SIGN_IDENTITY ($LEDGE_SIGN_IDENTITY) is not a \"Ledge\" certificate ($(echo $ids))." >&2
      exit 1
    fi
    if [ "$count" -gt 1 ]; then
      echo "ERROR: several \"Ledge\" certificates ($(echo $ids)). Set LEDGE_SIGN_IDENTITY to the SHA-1 used for previous releases." >&2
      exit 1
    fi
    echo "$id"; return
  fi
  if [ -n "${LEDGE_SIGN_IDENTITY:-}" ]; then echo "$LEDGE_SIGN_IDENTITY"; return; fi
  if [ -n "$id" ]; then echo "$id"; return; fi
  id="$(security find-identity -v -p codesigning ${KEYCHAIN_ARGS[@]+"${KEYCHAIN_ARGS[@]}"} 2>/dev/null |
    awk -F'"' '/Developer ID Application|Apple Development/{print $2; exit}')"
  echo "WARNING: no \"Ledge\" certificate; signing with ${id:-ad hoc}. Run scripts/make-signing-cert.sh." >&2
  echo "${id:--}"
}

if [ "$MODE" = "--print-identity" ]; then
  MODE="${2:-}"
  choose_identity
  exit 0
fi

# Constant values let appintentsmetadataprocessor describe the Shortcuts actions (Xcode does this itself).
PROTOCOLS="$PWD/scripts/appintents-protocols.json"
SWIFT_FLAGS=(-Xswiftc -emit-const-values -Xswiftc -Xfrontend -Xswiftc -const-gather-protocols-file
             -Xswiftc -Xfrontend -Xswiftc "$PROTOCOLS")
swift build -c release --arch arm64 "${SWIFT_FLAGS[@]}"
BINDIR="$(swift build -c release --arch arm64 "${SWIFT_FLAGS[@]}" --show-bin-path)"
BIN="$BINDIR/Ledge"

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
VERSION="$(/usr/libexec/PlistBuddy -c 'Print CFBundleShortVersionString' Resources/Info.plist)"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print CFBundleVersion' Resources/Info.plist)"

# Shortcuts actions: Contents/Resources/Metadata.appintents.
make_intents_metadata() {
  local work consts xcode
  if ! xcrun --find appintentsmetadataprocessor >/dev/null 2>&1; then
    echo "WARNING: appintentsmetadataprocessor not found (install Xcode); Shortcuts actions left out." >&2
    return 1
  fi
  consts="$(find "$PWD/.build" -path '*/Ledge.build/Release/*' -name '*.swiftconstvalues' 2>/dev/null || true)"
  [ -n "$consts" ] || { echo "WARNING: no constant values from the compiler; Shortcuts actions left out." >&2; return 1; }
  work="$(mktemp -d)"
  find "$PWD/Sources/Ledge" -name '*.swift' > "$work/sources.txt"
  printf '%s\n' "$consts" > "$work/consts.txt"
  xcode="$(xcodebuild -version 2>/dev/null | awk '/Build version/ {print $3}')"
  xcrun appintentsmetadataprocessor --quiet-warnings --force \
    --output "$APP/Contents/Resources" --toolchain-dir "$(dirname "$(dirname "$(dirname "$(xcrun --find swift)")")")" \
    --module-name Ledge --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "${xcode:-0}" \
    --platform-family macOS --deployment-target 26.0 --target-triple arm64-apple-macos26.0 \
    --source-file-list "$work/sources.txt" --swift-const-vals-list "$work/consts.txt" >/dev/null 2>"$work/log" \
    || { cat "$work/log" >&2; rm -rf "$work"; return 1; }
  rm -rf "$work"
  grep -q AddFilesIntent "$APP/Contents/Resources/Metadata.appintents/extract.actionsdata"
}
if ! make_intents_metadata && [ "$MODE" = "--release" ]; then
  echo "ERROR: releases need the Shortcuts actions." >&2
  exit 1
fi

# Share extension: Contents/PlugIns/LedgeShare.appex, sandboxed, signed before the app.
APPEX="$APP/Contents/PlugIns/LedgeShare.appex"
mkdir -p "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"
cp "$BINDIR/LedgeShare" "$APPEX/Contents/MacOS/LedgeShare"
cp Resources/Share/Info.plist "$APPEX/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set CFBundleShortVersionString $VERSION" -c "Set CFBundleVersion $BUILD" "$APPEX/Contents/Info.plist"
cp -R Resources/Share/*.lproj "$APPEX/Contents/Resources/"
cp Resources/AppIcon.icns "$APPEX/Contents/Resources/AppIcon.icns"

IDENTITY="$(choose_identity)"
SIGN=(--force --options runtime --sign "$IDENTITY")
if [ "$IDENTITY" != "-" ] && [ ${#KEYCHAIN_ARGS[@]} -gt 0 ]; then SIGN+=(--keychain "${KEYCHAIN_ARGS[0]}"); fi
codesign "${SIGN[@]}" --entitlements Resources/Share/LedgeShare.entitlements "$APPEX"
codesign "${SIGN[@]}" --entitlements Resources/Ledge.entitlements "$APP"
codesign --verify --strict --deep "$APP"
if [ "$IDENTITY" = "-" ]; then echo "Built $APP (signed ad hoc)"; else echo "Built $APP (signed with $IDENTITY)"; fi

case "$MODE" in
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
