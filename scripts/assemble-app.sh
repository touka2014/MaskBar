#!/bin/zsh
# Assemble a fresh, unsigned bundle. The caller chooses exactly one signing path.
set -euo pipefail
cd "${0:A:h:h}"
app=$1
mode=$2
arch=${3:-${MASKBAR_ARCH:-$(uname -m)}}
[[ ! -e "$app" && ! -L "$app" && "${app:t}" == MaskBar.app ]]
[[ "$mode" == debug || "$mode" == release ]]
source scripts/architecture.zsh
validate_arch "$arch"
flags=(-c "$mode" -Xswiftc -DMASKBAR_DISTRIBUTION)
if [[ "$mode" == release ]]; then flags+=(-Xlinker -dead_strip); fi
mkdir -p "$app/Contents/"{MacOS,Resources}
if [[ "$arch" == universal ]]; then
    swift build --build-system native "${flags[@]}" --triple arm64-apple-macosx14.0
    swift build --build-system native "${flags[@]}" --triple x86_64-apple-macosx14.0
    arm_dir=$(swift build --build-system native -c "$mode" --triple arm64-apple-macosx14.0 --show-bin-path)
    x86_dir=$(swift build --build-system native -c "$mode" --triple x86_64-apple-macosx14.0 --show-bin-path)
    diff -qr "$arm_dir/MaskBar_MaskBarCore.bundle" "$x86_dir/MaskBar_MaskBarCore.bundle" >/dev/null
    /usr/bin/lipo -create "$arm_dir/MaskBar" "$x86_dir/MaskBar" -output "$app/Contents/MacOS/MaskBar"
    bin_dir="$arm_dir"
else
    if [[ "$arch" == "$(uname -m)" ]]; then
        swift build --build-system native "${flags[@]}"
        bin_dir=$(swift build --build-system native -c "$mode" --show-bin-path)
    else
        swift build --build-system native "${flags[@]}" --triple "${arch}-apple-macosx14.0"
        bin_dir=$(swift build --build-system native -c "$mode" --triple "${arch}-apple-macosx14.0" --show-bin-path)
    fi
    cp -X "$bin_dir/MaskBar" "$app/Contents/MacOS/MaskBar"
fi
if [[ "$mode" == release ]]; then
    /usr/bin/strip -S "$app/Contents/MacOS/MaskBar"
fi
cp -X Resources/Info.plist "$app/Contents/"
cp -X LICENSE Resources/MaskBarIcon.png "$app/Contents/Resources/"
cp -RX "$bin_dir/MaskBar_MaskBarCore.bundle" "$app/Contents/Resources/"
zsh scripts/build-icon.sh "$app/Contents/Resources/AppIcon.icns"
