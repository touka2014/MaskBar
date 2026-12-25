#!/bin/zsh
set -euo pipefail

task_root="${0:A:h:h}"
task_output="${1:-$task_root/dist/AppIcon.icns}"
mkdir -p "${task_output:h}"
task_temp="$(mktemp -d "${TMPDIR:-/tmp}/maskbar-icon.XXXXXX")"
trap 'rm -rf -- "$task_temp"' EXIT
task_iconset="$task_temp/AppIcon.iconset"
mkdir -p "$task_iconset"
for task_size in 16 32 128 256 512; do
    /usr/bin/sips -z "$task_size" "$task_size" "$task_root/Resources/MaskBarIcon.png" \
        --out "$task_iconset/icon_${task_size}x${task_size}.png" >/dev/null
    task_retina=$((task_size * 2))
    /usr/bin/sips -z "$task_retina" "$task_retina" "$task_root/Resources/MaskBarIcon.png" \
        --out "$task_iconset/icon_${task_size}x${task_size}@2x.png" >/dev/null
done
/usr/bin/iconutil -c icns "$task_iconset" -o "$task_output"
