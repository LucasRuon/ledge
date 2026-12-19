#!/usr/bin/env bash
# Decide whether this commit publishes a release.
#   scripts/release-plan.sh            on main: publish when Resources/Info.plist has a version without a tag
#   scripts/release-plan.sh <base-ref> on a pull request: check a version bump against the base branch
#
# A new version needs release notes in docs/releases/<version>.md (see docs/releases/README.md),
# and must be greater than the base version. Prints version=, tag=, publish= (also to GITHUB_OUTPUT).
set -euo pipefail
cd "$(dirname "$0")/.."

BASE="${1:-}"
plist_version() { /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$1" 2>/dev/null || plutil -extract CFBundleShortVersionString raw -o - "$1"; }

VERSION="$(plist_version Resources/Info.plist)"
TAG="v$VERSION"
[[ "$VERSION" =~ ^[0-9]+(\.[0-9]+)*$ ]] || { echo "::error::Version \"$VERSION\" is not dotted numbers." >&2; exit 1; }

tag_exists() { git rev-parse -q --verify "refs/tags/$TAG" >/dev/null || git ls-remote --exit-code --tags origin "refs/tags/$TAG" >/dev/null 2>&1; }
need_notes() {
  [ -s "docs/releases/$VERSION.md" ] || { echo "::error::Version $VERSION needs release notes in docs/releases/$VERSION.md." >&2; exit 1; }
  python3 scripts/release-notes.py "$VERSION" 0000 >/dev/null
}

PUBLISH=false
if [ -n "$BASE" ]; then
  BASE_VERSION="$(git show "$BASE:Resources/Info.plist" > "${TMPDIR:-/tmp}/ledge-base.plist" && plist_version "${TMPDIR:-/tmp}/ledge-base.plist")"
  if [ "$VERSION" != "$BASE_VERSION" ]; then
    highest="$(printf '%s\n%s\n' "$BASE_VERSION" "$VERSION" | sort -V | tail -n 1)"
    [ "$highest" = "$VERSION" ] || { echo "::error::Version $VERSION is lower than $BASE_VERSION on the base branch." >&2; exit 1; }
    if tag_exists; then echo "::error::$TAG already exists. Bump the version." >&2; exit 1; fi
    need_notes
    echo "This pull request releases $VERSION once merged."
  fi
elif ! tag_exists; then
  need_notes
  PUBLISH=true
fi

for line in "version=$VERSION" "tag=$TAG" "publish=$PUBLISH"; do
  echo "$line"
  if [ -n "${GITHUB_OUTPUT:-}" ]; then echo "$line" >> "$GITHUB_OUTPUT"; fi
done
