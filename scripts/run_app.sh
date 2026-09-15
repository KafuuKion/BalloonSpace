#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/build_app.sh" debug
APP_EXECUTABLE="$ROOT/build/BalloonSpace.app/Contents/MacOS/BalloonSpace"

if [[ ! -x "$APP_EXECUTABLE" ]]; then
  echo "Launch failed: $APP_EXECUTABLE is missing or not executable." >&2
  exit 1
fi

echo "Launching exactly: $APP_EXECUTABLE"
exec "$APP_EXECUTABLE"
