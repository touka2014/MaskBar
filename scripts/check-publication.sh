#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
source scripts/architecture.zsh
verify=all
case "${1:-}" in
    --verify-only|--archive-only) verify=$1; shift; (( $# == 1 )) || exit 2 ;;
    *) (( $# <= 1 )) || exit 2 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
arch="${MASKBAR_ARCH:-$(uname -m)}"
validate_arch "$arch"
zip="MaskBar-macOS-${arch}.zip"

publish_fixture() {
    zsh -eu -c '
        task_dist=$1
        task_stage=$(mktemp -d "$task_dist/.test.XXXXXX")
        source scripts/publication.zsh
        mkdir "$task_stage/MaskBar.app"
        print "$2" > "$task_stage/MaskBar.app/identity"
        print "$2" > "$task_stage/$task_artifacts[2]"
        step=0
        interrupt=$3
        mv() {
            (( ++step ))
            if (( step == -interrupt )); then return 1; fi
            /bin/mv "$@"
            if (( step == interrupt )); then kill -TERM $$; fi
        }
        publish_artifacts
    ' fixture "$tmp" "$1" "$2"
}
verify_pair() {
    cmp "$tmp/MaskBar.app/identity" "$tmp/$zip"
    (cd "$tmp" && /usr/bin/shasum -a 256 -c SHA256SUMS.txt >/dev/null)
}
if [[ "$verify" == all ]]; then
    for point in {1..3} {-3..-1}; do
        if publish_fixture first "$point" 2>/dev/null; then exit 1; fi
        [[ ! -e "$tmp/$zip" && ! -e "$tmp/MaskBar.app" && ! -e "$tmp/SHA256SUMS.txt" ]]
    done
    publish_fixture original 0
    for point in {1..6} {-6..-1}; do
        if publish_fixture next "$point" 2>/dev/null; then exit 1; fi
        verify_pair
        [[ "$(<"$tmp/$zip")" == original ]]
    done
    writers=()
    for i in {1..6}; do
        publish_fixture "writer-$i" 0 &
        writers+=($!)
    done
    for writer in $writers; do wait "$writer"; done
    verify_pair
    [[ "$(<"$tmp/$zip")" == writer-* && ! -e "$tmp/MaskBar.app/MaskBar.app" ]]
    original=$(<"$tmp/$zip")
    for other in arm64 x86_64 universal; do
        if [[ "$other" != "$arch" ]]; then
            if MASKBAR_ARCH="$other" publish_fixture mixed 0 2>/dev/null; then exit 1; fi
            [[ ! -e "$tmp/MaskBar-macOS-$other.zip" && "$(<"$tmp/$zip")" == "$original" ]]
            verify_pair
        fi
    done
    print "Publication checks passed: 9 interruptions, 9 failed moves, 6 concurrent writers, mixed architectures refused"
fi
if [[ $# == 1 ]]; then
    dist=${1:A}
    /usr/bin/python3 -B scripts/privacy.py extract "$dist" "$tmp/extracted"
    app="$tmp/extracted/MaskBar.app"
    /usr/bin/python3 -B scripts/privacy.py check "$app" "$dist/$zip"
    if [[ "$verify" != --archive-only ]]; then
        diff -qr "$dist/MaskBar.app" "$app"
    fi
    cmp Resources/Info.plist "$app/Contents/Info.plist"
    if [[ "$arch" != universal && "$arch" != "$(uname -m)" ]]; then
        print "Cross-build verified statically. Run smoke checks on the target architecture."
        exit 0
    fi
    "$app/Contents/MacOS/MaskBar" --check-overlay
    "$app/Contents/MacOS/MaskBar" --check-localization
fi
