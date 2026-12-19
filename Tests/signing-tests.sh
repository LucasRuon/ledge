#!/usr/bin/env bash
# Test the Ledge certificate script and build.sh's choice of signing identity,
# without network access or a Swift build (ported from Printou's Tests/signing-tests.sh).
# Certificates live only in temporary keychains. Clean them up and restore
# the user’s keychain search list on exit. Never open the login keychain.
# Usage: bash Tests/signing-tests.sh
set -euo pipefail
cd "$(dirname "$0")/.."
here=$PWD
root=$(mktemp -d)
keychains_before=$(security list-keychains -d user)

# Take only this run's temporary keychains out of the search list; anything else (even added meanwhile) stays.
restore_keychains() {
    local list=() k changed=0
    while IFS= read -r k; do
        k=${k#"${k%%[![:space:]]*}"}; k=${k#\"}; k=${k%\"}
        [ -n "$k" ] || continue
        case "$k" in "$root"/* | "$(cd "$root" && pwd -P)"/*) changed=1 ;; *) list+=("$k") ;; esac
    done < <(security list-keychains -d user)
    [ "$changed" = 1 ] || return 0
    security list-keychains -d user -s ${list[@]+"${list[@]}"}
}
finish() {
    local kc
    for kc in "$root"/*.keychain-db "$root"/runner*/ledge-signing/*.keychain-db; do
        [ -e "$kc" ] && security delete-keychain "$kc" 2>/dev/null || true
    done
    restore_keychains || true
    rm -rf "$root"
}
trap finish EXIT
failures=0

check() { # check <label> <command...>
    local label=$1
    shift
    if "$@" >/dev/null 2>&1; then echo "✅ release: $label"; else echo "❌ release: $label"; failures=$((failures + 1)); fi
}

# Keep identities from the calling environment out of these tests.
unset LEDGE_SIGN_IDENTITY LEDGE_SIGN_KEYCHAIN LEDGE_KEYCHAIN LEDGE_SIGN_P12 LEDGE_SIGN_P12_PASSWORD GITHUB_ENV

new_keychain() { # new_keychain <file>
    security create-keychain -p test "$1"
    restore_keychains # create-keychain can modify the user’s search list
    security set-keychain-settings "$1"
    security unlock-keychain -p test "$1"
}
ledge_sha1s() { # SHA-1 hashes of Ledge certificates in this keychain
    security find-certificate -a -c Ledge -Z "$1" 2>/dev/null | awk '/^SHA-1 hash:/{print $3}'
}
lower() { tr 'A-F' 'a-f'; }
# No Ledge certificate in a keychain that can still be read (an unreadable keychain is not "empty").
no_ledge_cert() { security show-keychain-info "$1" >/dev/null 2>&1 && [ -z "$(ledge_sha1s "$1")" ]; }
requirement() { codesign -d -r- "$1" 2>/dev/null; }

# --- make-signing-cert.sh -------------------------------------------------------------------------------
kc="$root/ledge.keychain-db"
new_keychain "$kc"
out="$root/signing"
set +e
LEDGE_KEYCHAIN="$kc" scripts/make-signing-cert.sh "$out" > "$root/cert1.log" 2>&1
cert_rc=$?
set -e
sha1=$(ledge_sha1s "$kc" | head -n 1)
sha1_lower=$(printf '%s' "$sha1" | lower)

# The login keychain is the default. Stub security so the real keychain stays closed.
fakebin_login="$root/fakebin-login"
mkdir -p "$fakebin_login"
security find-certificate -a -c Ledge -p "$kc" > "$root/ledge.pem" 2>/dev/null || true
cat > "$fakebin_login/security" <<SH
#!/bin/bash
echo "\$*" >> "$root/security-login.log"
case "\$1" in
    login-keychain) echo '    "$root/mock-login.keychain-db"' ;;
    find-certificate) case "\$*" in *"$root/mock-login.keychain-db"*) cat "$root/ledge.pem" ;; esac ;;
    *) exit 1 ;;
esac
SH
chmod +x "$fakebin_login/security"
set +e
PATH="$fakebin_login:$PATH" scripts/make-signing-cert.sh "$root/signing-login" > /dev/null 2>&1
login_rc=$?
empty_kc="$root/empty.keychain-db"
new_keychain "$empty_kc"
run_id=$(basename "$root") # unique per run: cleanup only removes folders these tests created
# Folders under build/ that already existed before this run are never removed (listed before any test runs).
preexisting=" $(ls -d "$here"/build/signing-*-"$run_id" 2>/dev/null | tr '\n' ' ') "
remove_own() { case "$preexisting" in *" $1 "*) ;; *) rm -rf "$1" ;; esac; }
LEDGE_KEYCHAIN="$empty_kc" scripts/make-signing-cert.sh "$here/build/signing-in-repo-$run_id" > /dev/null 2>&1
inrepo_rc=$?
lower_here="$(printf '%s' "$here" | tr '[:upper:]' '[:lower:]')"
case_dir="$lower_here/build/signing-case-$run_id"
case_rc=skip
# Only where the other capitalization is the same folder (case-insensitive volumes, the macOS default).
if [ "$lower_here" -ef "$here" ]; then
    LEDGE_KEYCHAIN="$empty_kc" scripts/make-signing-cert.sh "$case_dir" > /dev/null 2>&1
    case_rc=$?
fi
set -e

cert_created_signs() {
    [ "$cert_rc" = 0 ] || return 1
    [ -n "$sha1" ] || return 1
    [ -s "$out/ledge-assinatura.p12" ] || return 1
    [ "$(stat -f %Lp "$out/ledge-assinatura.p12")" = 600 ] || return 1
    [ "$(stat -f %Lp "$out/ledge-assinatura-senha.txt")" = 600 ] || return 1
    grep -q "$sha1" "$root/cert1.log" || return 1
    grep -q "gh secret set LEDGE_SIGN_P12" "$root/cert1.log" || return 1
    grep -q "gh secret set LEDGE_SIGN_P12_PASSWORD" "$root/cert1.log" || return 1
    # Check that codesign includes the certificate in the executable’s designated requirement.
    cp /bin/echo "$root/exe"
    codesign --force --keychain "$kc" --sign "$sha1" "$root/exe" || return 1
    requirement "$root/exe" | grep -qF "certificate leaf = H\"$sha1_lower\"" || return 1
    # Reject a destination inside the repository before creating files.
    [ "$inrepo_rc" != 0 ] || return 1
    [ ! -e "$here/build/signing-in-repo-$run_id" ] || return 1
    no_ledge_cert "$empty_kc" || return 1
    # The default is the login keychain.
    [ "$login_rc" = 1 ] || return 1
    grep -q "find-certificate.*$root/mock-login.keychain-db" "$root/security-login.log" || return 1
    [ ! -e "$root/signing-login" ]
}
check "new certificate signs an executable and exports a p12" cert_created_signs
remove_own "$here/build/signing-in-repo-$run_id" # only exists if the refusal regressed: never leave a key in the repository

other_case_refused() {
    [ "$case_rc" = skip ] && return 0 # case-sensitive volume: the other spelling is another folder
    [ "$case_rc" != 0 ] && [ ! -e "$here/build/signing-case-$run_id" ] && no_ledge_cert "$empty_kc"
}
check "reject the repository path in different capitalization" other_case_refused
remove_own "$here/build/signing-case-$run_id"

existing_not_recreated() {
    local rc=0
    LEDGE_KEYCHAIN="$kc" scripts/make-signing-cert.sh "$root/signing2" || rc=$?
    [ "$rc" = 1 ] || return 1
    [ "$(ledge_sha1s "$kc" | wc -l | tr -d ' ')" = 1 ] || return 1
    [ "$(ledge_sha1s "$kc")" = "$sha1" ] || return 1
    [ ! -e "$root/signing2" ]
}
check "existing certificate is preserved" existing_not_recreated

# Refusals: exit code 2, nothing imported into the keychain, nothing written or overwritten.
make_cert() { # make_cert <folder> → exit code; output in $root/make.log
    local rc=0
    LEDGE_KEYCHAIN="$empty_kc" scripts/make-signing-cert.sh "$1" > "$root/make.log" 2>&1 || rc=$?
    echo "$rc"
}
refused() { [ "$1" = 2 ] && no_ledge_cert "$empty_kc"; }

saved_password_kept() {
    local dir="$root/pass-exists"
    mkdir -p "$dir" && echo old > "$dir/ledge-assinatura-senha.txt"
    refused "$(make_cert "$dir")" || return 1
    [ "$(cat "$dir/ledge-assinatura-senha.txt")" = old ] && [ ! -e "$dir/ledge-assinatura.p12" ]
}
check "never overwrite an existing password file" saved_password_kept

saved_p12_kept() {
    local dir="$root/p12-exists"
    mkdir -p "$dir" && echo old > "$dir/ledge-assinatura.p12"
    refused "$(make_cert "$dir")" || return 1
    [ "$(cat "$dir/ledge-assinatura.p12")" = old ] && [ ! -e "$dir/ledge-assinatura-senha.txt" ]
}
check "never overwrite an existing p12" saved_p12_kept

dangling_symlink_refused() { # dangling_symlink_refused <file name>
    local dir="$root/link-$1"
    mkdir -p "$dir" && ln -s "$root/link-target-$1" "$dir/$1"
    refused "$(make_cert "$dir")" || return 1
    [ ! -e "$root/link-target-$1" ] && [ -L "$dir/$1" ]
}
check "reject a dangling symlink at the p12 destination" dangling_symlink_refused ledge-assinatura.p12
check "reject a dangling symlink at the password destination" dangling_symlink_refused ledge-assinatura-senha.txt

# ".." through a folder that does not exist yet hides the repository from the first check.
made_build=0
[ -d "$here/build" ] || { mkdir "$here/build" && made_build=1; }
root_phys=$(cd "$root" && pwd -P)
ups=""
depth=$(printf '%s' "$root_phys" | tr -cd / | wc -c | tr -d ' ')
for _ in $(seq 0 "$depth"); do ups="$ups/.."; done # climb out of nx-dotdot and up to /
dotdot_refused() {
    local target="$here/build/signing-dotdot-$run_id"
    [ ! -e "$target" ] || return 1
    refused "$(make_cert "$root/nx-dotdot$ups$target")" || return 1
    [ "$(cd "$target" 2>/dev/null && pwd -P)" = "$(cd "$here" && pwd -P)/build/signing-dotdot-$run_id" ] || return 1 # the path really led here
    [ -z "$(ls -A "$target")" ]
}
check "reject a path that reaches the repository through .." dotdot_refused
remove_own "$here/build/signing-dotdot-$run_id"

symlink_into_repo_refused() {
    local target="$here/build/signing-link-$run_id"
    [ ! -e "$target" ] || return 1
    ln -s "$here/build" "$root/repo-link"
    refused "$(make_cert "$root/nx-link/../repo-link/signing-link-$run_id")" || return 1
    [ -d "$target" ] || return 1 # the path really led here
    [ -z "$(ls -A "$target")" ]
}
check "reject a path that reaches the repository through a symlink" symlink_into_repo_refused
remove_own "$here/build/signing-link-$run_id"
if [ "$made_build" = 1 ]; then rmdir "$here/build" 2>/dev/null || true; fi

import_failure_keeps_key() {
    local dir="$root_phys/import-fails" rc=0 # the message names the physical path
    LEDGE_KEYCHAIN="$root/missing.keychain-db" scripts/make-signing-cert.sh "$dir" > "$root/import.log" 2>&1 || rc=$?
    [ "$rc" = 2 ] || return 1
    grep -qF "The key is saved in $dir/ledge-assinatura.p12" "$root/import.log" || return 1
    [ "$(stat -f %Lp "$dir/ledge-assinatura.p12")" = 600 ] || return 1
    [ "$(stat -f %Lp "$dir/ledge-assinatura-senha.txt")" = 600 ] || return 1
    /usr/bin/openssl pkcs12 -in "$dir/ledge-assinatura.p12" -noout -passin "file:$dir/ledge-assinatura-senha.txt"
}
check "save the key before importing it and say where it is when the import fails" import_failure_keeps_key

# A full disk while saving: the password copy fails after the .p12 was written.
fakebin_cp="$root/fakebin-cp"
mkdir -p "$fakebin_cp"
cat > "$fakebin_cp/cp" <<'SH'
#!/bin/bash
case "${@: -1}" in *-senha.txt) echo partial > "${@: -1}"; echo "cp: No space left on device" >&2; exit 1 ;; esac
exec /bin/cp "$@"
SH
chmod +x "$fakebin_cp/cp"
failed_copy_cleans_up() {
    local dir="$root_phys/copy-fails" rc=0
    PATH="$fakebin_cp:$PATH" LEDGE_KEYCHAIN="$empty_kc" scripts/make-signing-cert.sh "$dir" > "$root/copy.log" 2>&1 || rc=$?
    refused "$rc" || return 1
    grep -q "Removed the partial files" "$root/copy.log" || return 1
    [ ! -e "$dir/ledge-assinatura.p12" ] && [ ! -e "$dir/ledge-assinatura-senha.txt" ] || return 1
    # The folder is usable again right away. This imports a certificate: keep this the last use of $empty_kc.
    [ "$(make_cert "$dir")" = 0 ] && [ -s "$dir/ledge-assinatura.p12" ]
}
check "remove partial files when saving the key fails, so the folder can be reused" failed_copy_cleans_up

# Another run saved its password in the same folder meanwhile: a failure here must not delete it.
fakebin_race="$root/fakebin-race"
mkdir -p "$fakebin_race"
cat > "$fakebin_race/cp" <<'SH'
#!/bin/bash
case "${@: -1}" in *.p12) echo theirs > "$(dirname "${@: -1}")/ledge-assinatura-senha.txt"; echo "cp: No space left on device" >&2; exit 1 ;; esac
exec /bin/cp "$@"
SH
chmod +x "$fakebin_race/cp"
cleanup_spares_other_run() {
    local dir="$root_phys/race" kc2="$root/race.keychain-db" rc=0
    new_keychain "$kc2"
    PATH="$fakebin_race:$PATH" LEDGE_KEYCHAIN="$kc2" scripts/make-signing-cert.sh "$dir" > "$root/race.log" 2>&1 || rc=$?
    [ "$rc" = 2 ] || return 1
    [ "$(cat "$dir/ledge-assinatura-senha.txt")" = theirs ] && [ ! -e "$dir/ledge-assinatura.p12" ]
}
check "a failed save never removes a file another run created" cleanup_spares_other_run

# --- build.sh identity selection (stubbed security) ---------------------------------------------
fakebin="$root/fakebin"
mkdir -p "$fakebin"
cat > "$fakebin/security" <<'SH'
#!/bin/bash
[ "$1" = find-identity ] || exit 1
valid=0
for a in "$@"; do [ "$a" = -v ] && valid=1; done
dev='  1) 1111111111111111111111111111111111111111 "Apple Development: Test (ABCDE12345)"'
ledge='  2) 2222222222222222222222222222222222222222 "Ledge" (CSSMERR_TP_NOT_TRUSTED)'
echo "Policy: Code Signing"
if [ "$valid" = 0 ]; then
    echo "  Matching identities"
    case "$FAKE_IDS" in
        both) echo "$dev"; echo "$ledge" ;;
        dev) echo "$dev" ;;
        similar) echo '  2) 3333333333333333333333333333333333333333 "Ledge Test" (CSSMERR_TP_NOT_TRUSTED)'; echo "$dev" ;;
        expired) echo '  2) 4444444444444444444444444444444444444444 "Ledge" (CSSMERR_TP_CERT_EXPIRED)'; echo "$dev" ;;
        two) echo "$ledge"; echo '  3) 5555555555555555555555555555555555555555 "Ledge" (CSSMERR_TP_NOT_TRUSTED)' ;;
    esac
    echo "     identities found"
    echo
fi
echo "  Valid identities only"
case "$FAKE_IDS" in both | dev | similar | expired) echo "$dev" ;; esac
echo "     valid identities found"
SH
chmod +x "$fakebin/security"
choose() { # choose <both|dev|none|...> [--release] → stdout in $root/id.out, stderr in $root/id.err
    FAKE_IDS=$1 PATH="$fakebin:$PATH" scripts/build.sh --print-identity ${2:-} > "$root/id.out" 2> "$root/id.err"
}
warns() { grep -q 'no "Ledge" certificate' "$root/id.err" && grep -q "scripts/make-signing-cert.sh" "$root/id.err"; }

ledge_wins() {
    choose both || return 1
    [ "$(cat "$root/id.out")" = 2222222222222222222222222222222222222222 ] || return 1
    ! grep -q 'no "Ledge" certificate' "$root/id.err"
}
check "Ledge identity takes precedence over Apple Development" ledge_wins

only_dev() {
    choose dev || return 1
    [ "$(cat "$root/id.out")" = "Apple Development: Test (ABCDE12345)" ] || return 1
    warns
}
check "fallback to Apple Development produces a warning" only_dev

no_cert() {
    choose none || return 1
    [ "$(cat "$root/id.out")" = "-" ] || return 1
    warns
}
check "fallback to ad hoc signing produces a warning" no_cert

not_ledge() {
    choose "$1" || return 1
    [ "$(cat "$root/id.out")" = "Apple Development: Test (ABCDE12345)" ] || return 1
    warns
}
check "reject similar certificate names" not_ledge similar
check "reject expired Ledge certificate" not_ledge expired

# --- build.sh --release: only the app's own certificate ---------------------------------------------------
release_ledge() {
    choose both --release || return 1
    [ "$(cat "$root/id.out")" = 2222222222222222222222222222222222222222 ]
}
check "a release signs with the Ledge certificate" release_ledge

release_refuses() { # release_refuses <case> [LEDGE_SIGN_IDENTITY]
    local rc=0
    LEDGE_SIGN_IDENTITY="${2:-}" choose "$1" --release || rc=$?
    [ "$rc" != 0 ] && [ ! -s "$root/id.out" ]
}
check "a release refuses Apple Development alone" release_refuses dev
check "a release refuses no certificate at all" release_refuses none
check "a release refuses similar certificate names" release_refuses similar
check "a release refuses an expired Ledge certificate" release_refuses expired
check "a release refuses LEDGE_SIGN_IDENTITY when it is not a Ledge certificate" \
    release_refuses both 1111111111111111111111111111111111111111
check "a release refuses LEDGE_SIGN_IDENTITY patterns (literal match only)" release_refuses both '.*'
check "a release refuses to guess between two Ledge certificates" release_refuses two

release_chosen() {
    LEDGE_SIGN_IDENTITY=5555555555555555555555555555555555555555 choose two --release || return 1
    [ "$(cat "$root/id.out")" = 5555555555555555555555555555555555555555 ] || return 1
    LEDGE_SIGN_IDENTITY=2222222222222222222222222222222222222222 choose two --release || return 1
    [ "$(cat "$root/id.out")" = 2222222222222222222222222222222222222222 ]
}
check "LEDGE_SIGN_IDENTITY picks one of several Ledge certificates for a release" release_chosen

# None of this run's temporary keychains stays in the search list (other changes meanwhile are not ours to judge).
finish_keychains() {
    restore_keychains
    local now
    now=$(security list-keychains -d user) || return 1 # a failed query is not a pass
    ! grep -qF -e "$root/" -e "$(cd "$root" && pwd -P)/" <<<"$now"
}
check "signing tests leave the user's keychain search list as it was" finish_keychains

echo
if [ "$failures" = 0 ]; then echo "All signing checks passed"; else echo "$failures signing check(s) failed"; exit 1; fi
