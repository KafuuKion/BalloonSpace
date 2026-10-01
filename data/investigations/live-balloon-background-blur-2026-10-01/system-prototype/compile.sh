#!/bin/sh
set -eu
ROOT="$(cd "$(dirname "$0")/../../../../" && pwd)"
SOURCE="$ROOT/data/investigations/live-balloon-background-blur-2026-10-01/system-prototype/LiveBackgroundBlurPrototype.swift"
BUILD="$ROOT/.build-system-blur-prototype"
APP="$BUILD/LiveBackgroundBlurPrototype.app"
MACOS="$APP/Contents/MacOS"
LABEL="${COMPILE_LABEL:-}"
case "$LABEL" in
  ''|*[!a-zA-Z0-9_-]*) echo "Set COMPILE_LABEL to a new nonempty label containing letters, numbers, hyphens or underscores." >&2; exit 2 ;;
esac
RESULT="$ROOT/data/investigations/live-balloon-background-blur-2026-10-01/system-prototype/compile-result-$LABEL.json"
LOG="$ROOT/data/investigations/live-balloon-background-blur-2026-10-01/system-prototype/compile-$LABEL.log"
if [ -e "$RESULT" ] || [ -e "$LOG" ]; then
  echo "This compile label already has evidence; choose a new label to preserve it." >&2
  exit 2
fi
python3 - "$MACOS/LiveBackgroundBlurPrototype" <<'PY'
import pathlib, shlex, subprocess, sys
binary = pathlib.Path(sys.argv[1]).resolve()
for line in subprocess.check_output(["ps", "-axo", "pid=,command="], text=True).splitlines():
    fields = line.strip().split(maxsplit=1)
    if len(fields) != 2:
        continue
    try:
        argv = shlex.split(fields[1])
    except ValueError:
        continue
    if argv and pathlib.Path(argv[0]).resolve() == binary:
        raise SystemExit("The prototype App is running; quit it before replacing its bundle.")
PY
mkdir -p "$BUILD/module-cache" "$MACOS"
python3 - "$APP/Contents/Info.plist" <<'PY'
import plistlib, sys
info = {
    "CFBundleDevelopmentRegion": "en",
    "CFBundleExecutable": "LiveBackgroundBlurPrototype",
    "CFBundleIdentifier": "dev.kion.balloonspace.blur-prototype",
    "CFBundleName": "LiveBackgroundBlurPrototype",
    "CFBundlePackageType": "APPL",
    "CFBundleShortVersionString": "1.0",
    "CFBundleVersion": "1",
    "LSMinimumSystemVersion": "14.0",
}
with open(sys.argv[1], "wb") as f:
    plistlib.dump(info, f, sort_keys=True)
PY
set +e
xcrun swiftc \
  -parse-as-library \
  -module-cache-path "$BUILD/module-cache" \
  "$SOURCE" \
  -framework AppKit -framework QuartzCore -framework CoreImage \
  -o "$MACOS/LiveBackgroundBlurPrototype" >"$LOG" 2>&1
COMPILE_EXIT=$?
set -e
SOURCE_SHA="$(shasum -a 256 "$SOURCE" | awk '{print $1}')"
python3 - "$RESULT" "$SOURCE" "$SOURCE_SHA" "$COMPILE_EXIT" "$APP" "$MACOS/LiveBackgroundBlurPrototype" "$LOG" "$LABEL" <<'PY'
import json, pathlib, sys
out, source, sha, code, app, binary, log, label = sys.argv[1:]
pathlib.Path(out).write_text(json.dumps({
    "source_path": source,
    "source_sha256": sha,
    "compile_command": "xcrun swiftc -parse-as-library -module-cache-path .build-system-blur-prototype/module-cache LiveBackgroundBlurPrototype.swift -framework AppKit -framework QuartzCore -framework CoreImage",
    "compile_exit_code": int(code),
    "compile_label": label,
    "artifact_app_bundle": app,
    "artifact_binary": binary,
    "bundle_identifier": "dev.kion.balloonspace.blur-prototype",
    "compile_log": log,
    "launched": False,
    "gui_or_performance_validation": False,
}, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
PY
if [ "$COMPILE_EXIT" -ne 0 ]; then
  cat "$LOG"
  exit "$COMPILE_EXIT"
fi
