#!/bin/zsh
set -euo pipefail
cd "${0:A:h:h}"
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
for variant in baseline current; do
    flags=()
    if [[ "$variant" == baseline ]]; then
        git archive "${1:-main}" Sources/MaskBarCore | tar -xf - -C "$tmp"
        root="$tmp"
    else
        root="$PWD"
        flags=(-D REUSE)
    fi
    swiftc -O -whole-module-optimization -parse-as-library "${flags[@]}" \
        "$root"/Sources/MaskBarCore/{Settings,SettingsStore,BackgroundReconstruction}.swift \
        scripts/Benchmark.swift -o "$tmp/$variant"
    "$tmp/$variant" > "$tmp/$variant.tsv"
done
echo 'case,baseline_ns,current_ns,speedup'
paste "$tmp/baseline.tsv" "$tmp/current.tsv" | awk '
  $1 != $6 || $2 != $7 || $3 != $8 || NF != 10 { print "Mismatched workloads", $1 > "/dev/stderr"; exit 1 }
  { printf "%s,%.2f,%.2f,%.2f\n", $1,$4,$9,$4/$9 }'
if [[ -n "${RESULT_DIR:-}" ]]; then
    mkdir -p "$RESULT_DIR"
    cp "$tmp"/*.tsv "$RESULT_DIR/"
fi
