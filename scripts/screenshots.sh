#!/usr/bin/env bash
# Take the website screenshots with the installed Ledge: the shelf with sample items (light and dark)
# and Settings (English and Portuguese, light and dark), saved in site/images/.
#
#   ./scripts/screenshots.sh
#
# Run it from your own terminal: macOS asks once for Screen Recording permission for that terminal.
# Your shelf and Ledge's appearance and size settings are saved first and put back at the end.
# The shelf appears on the screen with the pointer; keep the pointer on a Retina display for sharp images.
set -euo pipefail
cd "$(dirname "$0")/.."

APP="${LEDGE_APP:-/Applications/Ledge.app}"
DOMAIN=io.github.lucasruon.ledge
SHELF="$HOME/Library/Application Support/Ledge/shelf.json"
OUT=site/images
[ -d "$APP" ] || { echo "Ledge is not at $APP (set LEDGE_APP)." >&2; exit 1; }
# One run at a time: a second run would back up the first run's sample shelf as if it were yours.
LOCK=/tmp/ledge-screenshots.lock
mkdir "$LOCK" 2>/dev/null || { echo "Another screenshot run is in progress (or remove $LOCK)." >&2; exit 1; }
WORK=""
trap 'rmdir "$LOCK"' EXIT # the lock never outlives this run, even if the next line fails
WORK="$(mktemp -d /tmp/ledge-screenshots.XXXXXX)" # plain characters: its paths go into ledge:// links

# Everything that can fail on its own happens before Ledge or its data are touched.
trap 'rm -rf "$WORK"; rmdir "$LOCK"' EXIT
swiftc -O scripts/screenshots/backdrop.swift -o "$WORK/backdrop"
swiftc -O scripts/screenshots/samples.swift -o "$WORK/samples"
mkdir -p "$WORK/samples-out" "$OUT"
"$WORK/samples" "$WORK/samples-out"
S="$WORK/samples-out"

# Quit Ledge first so nothing is written to the shelf after the backup; remember which copy was open.
was_running=false
running_app="$APP"
if pid="$(pgrep -x Ledge | head -n 1)" && [ -n "$pid" ]; then
  was_running=true
  binary="$(ps -o comm= -p "$pid")"
  running_app="${binary%/Contents/MacOS/*}"
fi
reopen() { if [ "$was_running" = true ]; then open "$running_app"; fi; }
trap 'reopen; rm -rf "$WORK"; rmdir "$LOCK"' EXIT
pkill -x Ledge 2>/dev/null || true
sleep 1

# Save what this script changes. A shelf that exists but can't be copied stops everything: never risk it.
mkdir -p "$(dirname "$SHELF")"
had_shelf=false
if [ -e "$SHELF" ]; then
  cp "$SHELF" "$WORK/shelf.json" || {
    echo "Could not back up $SHELF; nothing was changed." >&2
    exit 1
  }
  had_shelf=true
fi
saved_appearance="$(defaults read "$DOMAIN" appearance 2>/dev/null || true)"
saved_size="$(defaults read "$DOMAIN" shelfSize 2>/dev/null || true)"
# Ledge's own language list (Settings › Language writes it), one language per line; empty when not set.
saved_languages=()
while IFS= read -r line; do
  [ -n "$line" ] && saved_languages+=("$line")
done < <(defaults read "$DOMAIN" AppleLanguages 2>/dev/null | sed '1d;$d' | tr -d ' ",' || true)
restore() {
  pkill -x Ledge 2>/dev/null || true
  sleep 1
  if [ "$had_shelf" = true ]; then cp "$WORK/shelf.json" "$SHELF"; else rm -f "$SHELF"; fi
  if [ -n "$saved_appearance" ]; then defaults write "$DOMAIN" appearance "$saved_appearance"; else defaults delete "$DOMAIN" appearance 2>/dev/null || true; fi
  if [ -n "$saved_size" ]; then defaults write "$DOMAIN" shelfSize "$saved_size"; else defaults delete "$DOMAIN" shelfSize 2>/dev/null || true; fi
  if [ ${#saved_languages[@]} -gt 0 ]; then
    defaults write "$DOMAIN" AppleLanguages -array "${saved_languages[@]}"
  else
    defaults delete "$DOMAIN" AppleLanguages 2>/dev/null || true
  fi
  reopen
  rm -rf "$WORK"
  rmdir "$LOCK"
  echo "Your shelf and settings are back."
}
trap restore EXIT


# x y w h of Ledge's first window narrower (shelf) or wider (Settings) than 400 points.
ledge_window() {
  KIND="$1" swift -e 'import CoreGraphics
import Foundation
let wide = ProcessInfo.processInfo.environment["KIND"] == "wide"
let list = CGWindowListCopyWindowInfo(.optionOnScreenOnly, kCGNullWindowID) as! [[String: Any]]
for w in list where (w["kCGWindowOwnerName"] as? String) == "Ledge" {
    let b = w["kCGWindowBounds"] as! [String: Double]
    if (b["Width"]! > 400) == wide { print(w["kCGWindowNumber"]!, Int(b["X"]!), Int(b["Y"]!), Int(b["Width"]!), Int(b["Height"]!)); break }
}' 2>/dev/null
}

launch() { # appearance language
  pkill -x Ledge 2>/dev/null || true
  sleep 1
  defaults write "$DOMAIN" appearance "$1"
  # Set the language the way Settings does, so Settings shows it as chosen (no "restart" notice).
  defaults write "$DOMAIN" AppleLanguages -array "$2"
  open "$APP"
  sleep 3
}

shelf() { # appearance dark(1/0) output
  echo '[]' > "$SHELF"
  defaults write "$DOMAIN" shelfSize large
  launch "$1" en
  open "ledge://add?path=$S/Beach.png"; sleep 0.4
  open "ledge://add?url=https://github.com/LucasRuon/ledge"; sleep 0.4
  open "ledge://add?text=Meeting%20at%203%20pm%20%E2%80%94%20bring%20the%20signed%20contract"; sleep 0.4
  open "ledge://add?path=$S/Proposal.pdf"; sleep 0.4
  open "ledge://add?path=$S/Sunset.png&path=$S/Forest.png&path=$S/Mountains.png"; sleep 0.4
  open "ledge://show"; sleep 3
  read -r _ x y w h < <(ledge_window narrow)
  local pad=36
  "$WORK/backdrop" $((x - pad)) $((y - pad)) $((w + 2 * pad)) $((h + 2 * pad)) 6 "$2" &
  sleep 2
  screencapture -x -R"$((x - pad)),$((y - pad)),$((w + 2 * pad)),$((h + 2 * pad))" "$3"
  wait
  echo "Saved $3"
}

settings() { # appearance language output
  launch "$1" "$2"
  open "$APP" # opening it again shows Settings
  sleep 2
  read -r id _ < <(ledge_window wide)
  screencapture -x -o -l "$id" "$3"
  echo "Saved $3"
}

shelf dark 1 "$OUT/shelf-dark.png"
shelf light 0 "$OUT/shelf-light.png"
settings dark en "$OUT/settings-en-dark.png"
settings light en "$OUT/settings-en-light.png"
settings dark pt-BR "$OUT/settings-pt-dark.png"
settings light pt-BR "$OUT/settings-pt-light.png"
