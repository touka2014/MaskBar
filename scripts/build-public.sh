#!/bin/zsh
# Offline rehearsal or detached signature. Never access a signing key on Actions.
set -euo pipefail
release_root="${0:A:h:h}"
cd "$release_root"
source scripts/architecture.zsh
arch="${MASKBAR_ARCH:-$(uname -m)}"
validate_arch "$arch"
[[ -z "${GITHUB_ACTIONS:-}" ]] || { print -u2 "Local signing only"; exit 1; }
if [[ "${1:-}" == --sign-cloud ]]; then
    (( $# == 4 )) || { print -u2 "Usage: build-public.sh --sign-cloud folder tag commit"; exit 2; }
elif (( $# > 1 )); then print -u2 "Usage: build-public.sh [parent-directory]"; exit 2; fi
if [[ -n "${CODESIGN_IDENTITY:-}" && "$CODESIGN_IDENTITY" != - ]]; then
    print -u2 "Unset CODESIGN_IDENTITY before preparing a public release."
    exit 1
fi
release_key="$HOME/Library/Application Support/MaskBar Development/release-ed25519"
if [[ ! -O "$release_key" || -L "$release_key" || ! -f "$release_key" || $(stat -f %Lp "$release_key") != 600 ]]; then
    print -u2 "A private project release key with mode 600 is required. For local builds use build-app.sh."
    exit 1
fi
if [[ "${1:-}" == --sign-cloud ]]; then
    folder=${2:A}
    [[ -d "$folder" && ! -e "$folder/SHA256SUMS.txt.sig" && ! -L "$folder/SHA256SUMS.txt.sig" ]]
    stage=$(mktemp -d "$folder/.signature.XXXXXXXX")
    trap 'rm -r -- "$stage"' EXIT
    for file in MaskBar-macOS-universal.zip SHA256SUMS.txt; do
        [[ -f "$folder/$file" && ! -L "$folder/$file" ]]
        cp -X "$folder/$file" "$stage/$file"
    done
    /usr/bin/python3 -B scripts/release.py verify "$stage" "$3" "$4"
    /usr/bin/ssh-keygen -Y sign -f "$release_key" -n maskbar-release "$stage/SHA256SUMS.txt"
    /usr/bin/ssh-keygen -Y verify -f Resources/release_signers -I maskbar -n maskbar-release \
        -s "$stage/SHA256SUMS.txt.sig" < "$stage/SHA256SUMS.txt"
    for file in MaskBar-macOS-universal.zip SHA256SUMS.txt; do cmp "$folder/$file" "$stage/$file"; done
    ln "$stage/SHA256SUMS.txt.sig" "$folder/SHA256SUMS.txt.sig"
    print "Verified and signed the cloud manifest locally."
    exit 0
fi
parent="${1:-$release_root/dist/public}"
parent=${parent:A}
mkdir -p "$parent"
stage=$(mktemp -d "$parent/.staging.XXXXXXXX")
trap 'rm -r -- "$stage"' EXIT
trap 'exit 130' INT TERM HUP
out="$stage/ready"
mkdir -p "$out/assets"
/usr/bin/python3 scripts/privacy.py export "$out/source"
# Build only the reviewed snapshot, without any files from the old checkout's .build.
cp -R "$out/source" "$stage/work"
zsh "$stage/work/scripts/build-app.sh" "$stage/package" 2>&1 | \
    /usr/bin/python3 -u -c 'import sys
for line in sys.stdin:
    print(line.replace(sys.argv[1], "<stage>"), end="")' "$stage"
zip_name="MaskBar-macOS-${arch}.zip"
/usr/bin/python3 scripts/privacy.py check "$stage/package/MaskBar.app" "$stage/package/$zip_name"
zsh scripts/check-publication.sh "$stage/package"
cp -X "$stage/package/$zip_name" "$stage/package/SHA256SUMS.txt" "$out/assets/"
(
    cd "$out/assets"
    /usr/bin/ssh-keygen -Y sign -f "$release_key" -n maskbar-release SHA256SUMS.txt
    /usr/bin/ssh-keygen -Y verify -f "$out/source/Resources/release_signers" -I maskbar \
        -n maskbar-release -s SHA256SUMS.txt.sig < SHA256SUMS.txt
    /usr/bin/shasum -a 256 -c SHA256SUMS.txt
)
info="$out/source/Resources/Info.plist"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$info")
build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$info")
[[ "$version" == [0-9]* && "$version" != */* && "$build" == <-> ]]
dest="$parent/$version-build-$build-$arch.${stage:e}"
[[ ! -e "$dest" && ! -L "$dest" ]]
mv "$out" "$dest"
print -r -- "Local candidate directory: ${dest:t}"
