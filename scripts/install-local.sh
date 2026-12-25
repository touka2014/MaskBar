#!/bin/zsh
# Use a private stable identity for the installed app. Never produce a local signed ZIP.
set -euo pipefail
target="${DEV_APP_PATH:-$HOME/Applications/MaskBar.app}"
target=${target:a}
cd "${0:A:h:h}"
mode=release
action=install
backup=temporary
for option in "$@"; do
    case "$option" in
        --release) mode=release ;;
        --debug) mode=debug ;;
        --check-only) action=check ;;
        --trash-previous) backup=trash ;;
        *) print -u2 "Usage: install-local.sh [--debug|--release] [--check-only] [--trash-previous]"; exit 2 ;;
    esac
done
[[ "${target:t}" == MaskBar.app && ! -L "$target" ]] || { print -u2 "Invalid destination"; exit 1; }
identity="${MASKBAR_DEVELOPMENT_SHA1:-${CODESIGN_IDENTITY:-}}"
if [[ -n "$identity" && ( ${#identity} != 40 || "$identity" == *[^[:xdigit:]]* ) ]]; then
    print -u2 "Expected a development certificate fingerprint."
    exit 1
fi
config="$HOME/Library/Application Support/MaskBar Development"
pin="$config/apple-development.sha1"
mkdir -p -m 700 "$config"
[[ -O "$config" && ! -L "$config" && ! -L "$pin" ]]
available=$(/usr/bin/security find-identity -p codesigning -v |
    awk '/^[[:space:]]*[0-9]+\) [[:xdigit:]]+ "Apple Development:[[:space:]]/ && length($2)==40 {print $2}')
if [[ -f "$pin" ]]; then
    pinned=$(<"$pin")
    if [[ -n "$identity" && "$identity" != "$pinned" ]]; then
        print -u2 "Identity conflicts with the local pin. Use the pinned fingerprint."
        exit 1
    fi
    identity=$pinned
fi
if [[ -z "$identity" ]]; then identity="$available"; fi
if [[ ${#identity} != 40 || "$identity" == *[^[:xdigit:]]* ]] || ! grep -Fxq -- "$identity" <<< "$available"; then
    print -u2 "Choose a single valid Apple Development certificate by SHA-1. No ad-hoc fallback."
    exit 1
fi

mkdir -p "${target:h}"
zmodload zsh/system
: >> "$config/install.lock"
zsystem flock -t 0 "$config/install.lock" || { print -u2 "Another installation is running"; exit 1; }
stage=$(mktemp -d "${target:h}/.maskbar-install.XXXXXXXX")
trap 'if [[ -e "$stage/previous/MaskBar.app" ]]; then print -u2 "Recovery copy retained in $stage"; else rm -r -- "$stage"; fi' EXIT
trap 'exit 130' INT TERM HUP
app="$stage/MaskBar.app"
zsh scripts/assemble-app.sh "$app" "$mode" "$(uname -m)"
/usr/bin/codesign --force --sign "$identity" "$app"
/usr/bin/codesign --verify --deep --strict "$app"
/usr/bin/codesign -dvv "$app" 2>&1 | grep '^Authority=Apple Development:[[:space:]]' >/dev/null
id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' Resources/Info.plist)
if [[ -e "$target" ]]; then
    [[ ! -L "$target" && -d "$target" && -O "$target" ]]
    [[ $(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$target/Contents/Info.plist") == "$id" ]]
    if /usr/bin/codesign -dv "$target" 2>&1 | grep -Fx 'Signature=adhoc' >/dev/null; then
        print "Migrating from ad-hoc signing. macOS may request permissions again."
    else
        /usr/bin/codesign --verify --deep --strict "$target"
        designated() {
            /usr/bin/codesign -d -r- "$1" 2>/dev/null | sed -nE 's/^(# )?designated => //p' > "$2"
            [[ -s "$2" ]]
        }
        designated "$target" "$stage/old.req"
        designated "$app" "$stage/new.req"
        /usr/bin/codesign --verify -R "$stage/old.req" "$app"
        /usr/bin/codesign --verify -R "$stage/new.req" "$target"
    fi
fi
"$app/Contents/MacOS/MaskBar" --check-overlay
"$app/Contents/MacOS/MaskBar" --check-localization
if [[ "$action" == check ]]; then print "Local $mode checks passed. No installation."; exit 0; fi
if [[ ! -f "$pin" ]]; then (umask 077; setopt noclobber; print -r -- "$identity" > "$pin"); fi
swift scripts/Install.swift "$stage" "$target" "$id" "$backup"
print -r -- "Installed $mode at $target"
