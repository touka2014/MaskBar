#!/bin/zsh
# Compatibility entry point. The installer only closes the selected app.
set -euo pipefail
exec /bin/zsh "${0:A:h}/install-local.sh" --debug "$@"
