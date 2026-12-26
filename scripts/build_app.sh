#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIGURATION="${1:-debug}"
VARIANT="${2:-}"
BUILD_JOBS="${BALLOON_BUILD_JOBS:-2}"
ENABLE_MODULE_TESTABILITY="${BALLOON_ENABLE_MODULE_TESTABILITY:-0}"
WINDOW_CAPTURE_QA="${BALLOON_BUILD_WINDOW_CAPTURE_QA:-0}"
APP_OUTPUT_DIR="${BALLOON_BUILD_OUTPUT_DIR:-}"
if [[ -n "$APP_OUTPUT_DIR" && "$APP_OUTPUT_DIR" != /* ]]; then
  echo "BALLOON_BUILD_OUTPUT_DIR must be an absolute path." >&2
  exit 1
fi
BUILD_CACHE_VARIANT="${BALLOON_SWIFTPM_CACHE_VARIANT:-${BUILD_CACHE_VARIANT:-}}"
if [[ -z "$BUILD_CACHE_VARIANT" ]]; then
  if [[ "$VARIANT" == "dev" ]]; then BUILD_CACHE_VARIANT="dev"; else BUILD_CACHE_VARIANT="main"; fi
fi
case "$BUILD_CACHE_VARIANT" in
  main|dev|tasks/*) ;;
  *) echo "BALLOON_SWIFTPM_CACHE_VARIANT must be main, dev, or tasks/<slug>" >&2; exit 1 ;;
esac
case "$WINDOW_CAPTURE_QA" in
  0) ;;
  1) [[ "$CONFIGURATION" == "release" && "$BUILD_CACHE_VARIANT" == tasks/* && "$VARIANT" != "dev" ]] || {
    echo "Window capture QA requires an isolated Release task cache and a new versioned app." >&2; exit 1;
  } ;;
  *) echo "BALLOON_BUILD_WINDOW_CAPTURE_QA must be 0 or 1" >&2; exit 1 ;;
esac
SWIFT_EXTRA_ARGS=()
case "$ENABLE_MODULE_TESTABILITY" in
  0) ;;
  1) SWIFT_EXTRA_ARGS=(-Xswiftc -enable-testing) ;;
  *) echo "BALLOON_ENABLE_MODULE_TESTABILITY must be 0 or 1" >&2; exit 1 ;;
esac
SWIFT_FRONTEND_THREADS="${BALLOON_SWIFT_FRONTEND_THREADS:-}"
if [[ -n "$SWIFT_FRONTEND_THREADS" ]]; then
  if [[ ! "$SWIFT_FRONTEND_THREADS" =~ ^[1-9][0-9]*$ ]]; then
    echo "BALLOON_SWIFT_FRONTEND_THREADS must be a positive integer." >&2
    exit 1
  fi
  SWIFT_EXTRA_ARGS+=(-Xswiftc -num-threads -Xswiftc "$SWIFT_FRONTEND_THREADS")
fi
if [[ ! "$BUILD_JOBS" =~ ^[1-9][0-9]*$ ]]; then
  echo "BALLOON_BUILD_JOBS必须是正整数，当前值：$BUILD_JOBS" >&2
  exit 1
fi

APP_INFO_TEMPLATE="$ROOT/packaging/Info.plist"
APP_EXECUTABLE_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP_INFO_TEMPLATE" 2>/dev/null || true)"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_INFO_TEMPLATE" 2>/dev/null || true)"
BUNDLE_IDENTIFIER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_INFO_TEMPLATE" 2>/dev/null || true)"
BUILD_NUMBER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_INFO_TEMPLATE" 2>/dev/null || true)"
ICON_FILENAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$APP_INFO_TEMPLATE" 2>/dev/null || true)"
if [[ -z "$APP_EXECUTABLE_NAME" || -z "$VERSION" || -z "$BUNDLE_IDENTIFIER" || -z "$BUILD_NUMBER" || -z "$ICON_FILENAME" ]]; then
  echo "读不出 packaging/Info.plist 的可执行文件名、版本、build、bundle ID 或 icon 名称" >&2
  exit 1
fi
ICON_RESOURCE_NAME="$ICON_FILENAME"
if [[ "$ICON_RESOURCE_NAME" != *.icns ]]; then
  ICON_RESOURCE_NAME="$ICON_RESOURCE_NAME.icns"
fi
if [[ "$VARIANT" == "dev" ]]; then
  APP_FILENAME="BalloonSpaceDev.app"
else
  APP_FILENAME="BalloonSpace-$VERSION.app"
fi
APP="${APP_OUTPUT_DIR:-$ROOT/build}/$APP_FILENAME"
if [[ ( "$WINDOW_CAPTURE_QA" == 1 || -n "$APP_OUTPUT_DIR" ) && ( -e "$APP" || -L "$APP" ) ]]; then
  echo "This build requires a new bundle path: $APP" >&2
  exit 1
fi
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

cd "$ROOT"
# With only Command Line Tools installed, the macOS 27 SDK declares SwiftUI
# @State as a macro whose plugin ships with Xcode only, so fall back to MacOSX26.sdk.
if [[ -z "${SDKROOT:-}" && "$(xcode-select -p 2>/dev/null)" == */CommandLineTools ]]; then
  CLT_SDK26="$(xcode-select -p)/SDKs/MacOSX26.sdk"
  [[ -d "$CLT_SDK26" ]] && export SDKROOT="$CLT_SDK26" && echo "SDK: $SDKROOT"
fi
if [[ -n "${BALLOON_SWIFTPM_SCRATCH_PATH:-}" ]]; then
  SCRATCH_PATH="$BALLOON_SWIFTPM_SCRATCH_PATH"
  python3 "$ROOT/scripts/dev/storage_check.py" --project-root "$ROOT" --pre-build
else
  SCRATCH_PATH="$ROOT/data/build-cache/swiftpm/$BUILD_CACHE_VARIANT"
  python3 "$ROOT/scripts/dev/storage_check.py" --project-root "$ROOT" --pre-build --scratch-path "$SCRATCH_PATH"
fi
export SWIFTPM_MODULECACHE_OVERRIDE="$SCRATCH_PATH/module-cache"
export CLANG_MODULE_CACHE_PATH="$SCRATCH_PATH/clang-module-cache"
mkdir -p "$SWIFTPM_MODULECACHE_OVERRIDE" "$CLANG_MODULE_CACHE_PATH"
echo "Build jobs: $BUILD_JOBS (BALLOON_BUILD_JOBS)"
if [[ -n "$SWIFT_FRONTEND_THREADS" ]]; then
  echo "Swift frontend threads: $SWIFT_FRONTEND_THREADS (BALLOON_SWIFT_FRONTEND_THREADS)"
fi
echo "SwiftPM cache: $SCRATCH_PATH"
echo "Module testability: $ENABLE_MODULE_TESTABILITY (BALLOON_ENABLE_MODULE_TESTABILITY)"
echo "Build cache variant: $BUILD_CACHE_VARIANT (BALLOON_SWIFTPM_CACHE_VARIANT)"
swift build --jobs "$BUILD_JOBS" --disable-sandbox -c "$CONFIGURATION" --scratch-path "$SCRATCH_PATH" ${SWIFT_EXTRA_ARGS[@]+"${SWIFT_EXTRA_ARGS[@]}"}
BIN_DIR="$(swift build --jobs "$BUILD_JOBS" --disable-sandbox -c "$CONFIGURATION" --scratch-path "$SCRATCH_PATH" ${SWIFT_EXTRA_ARGS[@]+"${SWIFT_EXTRA_ARGS[@]}"} --show-bin-path)"
EXECUTABLE="$BIN_DIR/BalloonSpace"

if [[ ! -x "$EXECUTABLE" ]]; then
  echo "Build failed: executable not found at $EXECUTABLE" >&2
  exit 1
fi
if [[ ! -x "$BIN_DIR/balloonctl" ]]; then
  echo "Build failed: balloonctl companion not found in $BIN_DIR" >&2
  exit 1
fi

APP_PROCESS="$(basename "$APP")/Contents/MacOS/$APP_EXECUTABLE_NAME"
if [[ -z "$APP_OUTPUT_DIR" && "$VARIANT" != "dev" ]] && pgrep -f "$APP_PROCESS" >/dev/null 2>&1; then
  echo "检测到正在运行的BalloonSpace，先请它退出…"
  CTL="$BIN_DIR/balloonctl"
  [[ -x "$CTL" ]] && "$CTL" quit >/dev/null 2>&1 || true
  for _ in $(seq 1 100); do
    pgrep -f "$APP_PROCESS" >/dev/null 2>&1 || break
    sleep 0.1
  done
  if pgrep -f "$APP_PROCESS" >/dev/null 2>&1; then
    echo "$(basename "$APP")仍在运行，请先退出后重试（覆盖正在运行的二进制会让它卡死）" >&2
    exit 1
  fi
fi

if [[ -n "$APP_OUTPUT_DIR" ]]; then
  mkdir -p "$APP_OUTPUT_DIR"
  mkdir "$APP"
fi
mkdir -p "$MACOS" "$RESOURCES"
cp "$EXECUTABLE" "$MACOS/$APP_EXECUTABLE_NAME"
cp "$BIN_DIR/balloonctl" "$MACOS/balloonctl"
cp "$APP_INFO_TEMPLATE" "$CONTENTS/Info.plist"
chmod +x "$MACOS/$APP_EXECUTABLE_NAME"

# Required runtime resources are preflighted and copied by one fail-closed helper.
bash "$ROOT/scripts/package_resources.sh" "$ROOT" "$RESOURCES" "$ICON_FILENAME"

GIT_REVISION="$(git rev-parse --short HEAD 2>/dev/null || printf 'uncommitted')"
if RELEASE_INPUT_STATUS="$(git -C "$ROOT" status --porcelain --untracked-files=all -- \
  Package.swift Package.resolved packaging/Info.plist packaging/liquid/build-profile.json scripts/build_app.sh \
  scripts/package_resources.sh Sources Resources/meshes-v2 Resources/MenuBar \
  "Resources/$ICON_RESOURCE_NAME" 2>/dev/null)"; then
  if [[ -z "$RELEASE_INPUT_STATUS" ]]; then
    SOURCE_TREE_STATE="clean"
  else
    SOURCE_TREE_STATE="dirty"
  fi
else
  SOURCE_TREE_STATE="unknown"
fi
RELEASE_INPUTS_SHA256="$(python3 - "$ROOT" "$APP_INFO_TEMPLATE" "$ICON_RESOURCE_NAME" <<'PY'
import hashlib
import os
from pathlib import Path
import sys

root = Path(sys.argv[1])
info = Path(sys.argv[2])
icon = sys.argv[3]
files = {root / "Package.swift", root / "Package.resolved", info,
         root / "packaging/liquid/build-profile.json", root / "scripts/build_app.sh",
         root / "scripts/package_resources.sh", root / "Resources" / icon}
directories = ["Sources", "Resources/meshes-v2", "Resources/MenuBar"]


def fail_walk(error):
    raise error


for relative in directories:
    directory = root / relative
    if directory.is_dir() and not directory.is_symlink():
        for folder, _, filenames in os.walk(directory, onerror=fail_walk):
            files.update(Path(folder) / filename for filename in filenames)

manifest = hashlib.sha256()
for source in sorted(files, key=os.fsencode):
    if not source.is_file() or source.is_symlink():
        continue
    content = hashlib.sha256()
    with source.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            content.update(chunk)
    manifest.update(os.fsencode(source.relative_to(root)) + b"\t" + content.hexdigest().encode("ascii") + b"\n")
print(manifest.hexdigest())
PY
)"
if [[ ! "$RELEASE_INPUTS_SHA256" =~ ^[0-9a-f]{64}$ ]]; then
  echo "Could not compute release input fingerprint" >&2
  exit 1
fi
printf 'revision=%s\nbuilt_at=%s\nconfiguration=%s\nbuild_jobs=%s\nmodule_testability=%s\nbundle_profile=release\nswiftpm_cache_variant=%s\n' \
  "$GIT_REVISION" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$CONFIGURATION" "$BUILD_JOBS" "$ENABLE_MODULE_TESTABILITY" "$BUILD_CACHE_VARIANT" \
  > "$RESOURCES/BuildInfo.txt"
printf 'bundle_identifier=%s\nversion=%s\nbuild=%s\nsource_tree_state=%s\nrelease_inputs_sha256=%s\n' \
  "$BUNDLE_IDENTIFIER" "$VERSION" "$BUILD_NUMBER" "$SOURCE_TREE_STATE" "$RELEASE_INPUTS_SHA256" \
  >> "$RESOURCES/BuildInfo.txt"
if [[ "$WINDOW_CAPTURE_QA" == 1 ]]; then
  printf 'window_capture_qa=1\n' >> "$RESOURCES/BuildInfo.txt"
fi

# Ad hoc codesign with identifier-pinned designated requirement so TCC permissions survive rebuilds.
codesign --force --deep --sign - --identifier "$BUNDLE_IDENTIFIER" \
  --requirements "=designated => identifier \"$BUNDLE_IDENTIFIER\"" "$APP" >/dev/null 2>&1 || { echo "codesign failed" >&2; exit 1; }

if [[ ! -x "$MACOS/$APP_EXECUTABLE_NAME" ]]; then
  echo "Packaging failed: bundle executable is not runnable." >&2
  exit 1
fi

echo "Built: $APP"
echo "Version: $VERSION (build $BUILD_NUMBER)"
echo "Bundle ID: $BUNDLE_IDENTIFIER"
echo "Executable: $MACOS/$APP_EXECUTABLE_NAME"
echo "Revision: $GIT_REVISION"
echo "Build jobs: $BUILD_JOBS"
