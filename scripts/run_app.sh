#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
"$ROOT/scripts/build_app.sh" debug
# 包名带版本号（需求方2026-09-20定案），版本取自`packaging/Info.plist`，与`build_app.sh`同一处。
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/packaging/Info.plist" 2>/dev/null || true)"
if [[ -z "$VERSION" ]]; then
  echo "读不出 packaging/Info.plist 的 CFBundleShortVersionString" >&2
  exit 1
fi
APP_EXECUTABLE="$ROOT/build/BalloonSpace-$VERSION.app/Contents/MacOS/BalloonSpace"

if [[ ! -x "$APP_EXECUTABLE" ]]; then
  echo "Launch failed: $APP_EXECUTABLE is missing or not executable." >&2
  exit 1
fi

echo "Launching exactly: $APP_EXECUTABLE"
exec "$APP_EXECUTABLE"
