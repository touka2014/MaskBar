#!/bin/zsh
# Build an ad-hoc app for source users. Never put a developer certificate in a ZIP.
set -euo pipefail
task_root="${0:A:h:h}"
(( $# <= 1 )) || { print -u2 "Usage: build-app.sh [output-directory]"; exit 2; }
cd "$task_root"
if [[ -n "${CODESIGN_IDENTITY:-}" && "$CODESIGN_IDENTITY" != - ]]; then
    print -u2 "Personal signing is only supported by scripts/install-local.sh."
    exit 1
fi
task_arch="${MASKBAR_ARCH:-$(uname -m)}"
source scripts/architecture.zsh
validate_arch "$task_arch"
task_dist="${1:-$task_root/dist${MASKBAR_ARCH:+/$task_arch}}"
task_dist=${task_dist:A}
task_archive="$task_dist/MaskBar-macOS-${task_arch}.zip"
[[ ! -d "$task_archive" ]]
mkdir -p "$task_dist"
task_stage="$(mktemp -d "$task_dist/.build-app.XXXXXX")"
task_staged_app="$task_stage/MaskBar.app"
source "$task_root/scripts/publication.zsh"
zsh scripts/assemble-app.sh "$task_staged_app" release "$task_arch"
/usr/bin/codesign --force --sign - "$task_staged_app"
/usr/bin/python3 scripts/privacy.py package "$task_staged_app" "$task_stage/${task_archive:t}"
publish_artifacts
printf 'App built: %s\nArchive built: %s\nChecksums written: %s\n' "$task_dist/MaskBar.app" "$task_archive" "$task_dist/SHA256SUMS.txt"
