#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
if [[ $# -gt 1 || ( $# -eq 1 && "$1" != "--dry-run" ) ]]; then
  echo "Usage: $0 [--dry-run]" >&2
  exit 2
fi
# Use build_app.sh's dev identity so development runs preserve versioned deliveries.
profile_details="$(python3 - "$ROOT" <<'PY'
import json, os, plistlib, sys
from pathlib import Path
root = Path(sys.argv[1])
with (root / 'packaging/liquid/build-profile.json').open(encoding='utf-8') as f:
    flags = set(json.load(f)['modules']['BalloonSpace'])
source = 'nc7-ordinary1x-daily-svg' if {'BALLOONSPACE_NC7_ORDINARY1X_DAILY', 'BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE'} <= flags else 'generic'
profile = os.environ.get('BALLOONSPACE_BUILD_PROFILE') or source
if profile != source:
    sys.exit(f'Unsupported or mismatched bundle profile: {profile} (source: {source})')
template = root / ('packaging/Info.plist' if profile == 'generic' else 'packaging/SVGNext-Info.plist')
with template.open('rb') as f:
    info = plistlib.load(f)
version = info['CFBundleShortVersionString']
name = 'BalloonSpaceDev.app' if profile == 'generic' else 'BalloonSpaceNC7DailyDev.app'
print(profile)
print(root / 'build' / name)
print(info['CFBundleExecutable'] if profile != 'generic' else 'BalloonSpace')
PY
)"
profile="$(printf '%s\n' "$profile_details" | sed -n '1p')"
app="$(printf '%s\n' "$profile_details" | sed -n '2p')"
executable="$(printf '%s\n' "$profile_details" | sed -n '3p')"
if [[ "${1:-}" == "--dry-run" ]]; then
  printf 'profile=%s\napp=%s\nexecutable=%s/Contents/MacOS/%s\n' "$profile" "$app" "$app" "$executable"
  exit 0
fi
"$ROOT/scripts/build_app.sh" debug dev
# The built bundle is authoritative for its main executable.
executable="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")"
app_executable="$app/Contents/MacOS/$executable"
if [[ ! -x "$app_executable" ]]; then
  echo "Launch failed: $app_executable is missing or not executable." >&2
  exit 1
fi
echo "Launching exactly: $app_executable"
exec "$app_executable"
