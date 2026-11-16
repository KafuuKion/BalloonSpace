#!/bin/bash
set -euo pipefail
HERE="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
PYTHON="${PYTHON_BIN:-python3}"
# Trusted installed Git, not the GitAI PATH wrapper. No installation or chmod.
exec "$PYTHON" "$HERE/cleanup.py" --git "${GIT_BIN:-/usr/bin/git}" "$@"
