#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--dry-run" ) ]]; then
  echo "Usage: $0 [--dry-run]" >&2
  exit 2
fi
APP="$ROOT/build/BalloonSpaceDev.app"
EXECUTABLE="BalloonSpace"
if [[ "${1:-}" == "--dry-run" ]]; then
  printf 'profile=release\napp=%s\nexecutable=%s/Contents/MacOS/%s\n' "$APP" "$APP" "$EXECUTABLE"
  exit 0
fi
"$ROOT/scripts/build_app.sh" debug dev
APP_EXECUTABLE="$APP/Contents/MacOS/$EXECUTABLE"
if [[ ! -x "$APP_EXECUTABLE" ]]; then
  echo "Launch failed: $APP_EXECUTABLE is missing or not executable." >&2
  exit 1
fi
echo "Launching exactly: $APP_EXECUTABLE"
exec "$APP_EXECUTABLE"
