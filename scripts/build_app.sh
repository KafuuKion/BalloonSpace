#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIGURATION="${1:-debug}"
# 第二个参数给 dev 时打到另一个包名（决策168）：需求方常常正开着 build/BalloonSpace.app 在验收，
# 而离屏出图、跑基准这些只需要一个能跑的包。打到 BalloonSpaceDev.app 就不会碰他那一份，
# 也不必为了出一张图去结束他的实例。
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
# The active source profile selects a dedicated entry identity. Detect that
# identity from the same module profile read by Package.swift; never package a
# daily-runtime binary under the generic bundle ID.
SOURCE_PROFILE_KIND="$(python3 - "$ROOT/packaging/liquid/build-profile.json" <<'PY'
import json, sys
with open(sys.argv[1], encoding="utf-8") as stream:
    flags = set(json.load(stream)["modules"]["BalloonSpace"])
if "BALLOONSPACE_NC7_ORDINARY1X_DAILY" in flags and "BALLOONSPACE_SELF_CONTAINED_SVG_RELEASE" in flags:
    print("nc7-ordinary1x-daily-svg")
else:
    print("generic")
PY
)"
APP_BUNDLE_PROFILE="${BALLOONSPACE_BUILD_PROFILE:-$SOURCE_PROFILE_KIND}"
APP_INFO_TEMPLATE="$ROOT/packaging/Info.plist"
APP_EXECUTABLE_NAME="BalloonSpace"
INCLUDE_NC7_RESOURCES=0
INCLUDE_R141_OWNED_RESOURCES=0
SVG_AUTHORING_RUNTIME=""
case "$APP_BUNDLE_PROFILE" in
  generic)
    [[ "$SOURCE_PROFILE_KIND" == "generic" ]] || { echo "Generic bundle identity does not match source profile $SOURCE_PROFILE_KIND" >&2; exit 1; }
    ;;
  nc7-ordinary1x-daily-svg)
    [[ "$SOURCE_PROFILE_KIND" == "$APP_BUNDLE_PROFILE" ]] || { echo "Requested bundle profile does not match source profile $SOURCE_PROFILE_KIND" >&2; exit 1; }
    APP_INFO_TEMPLATE="$ROOT/packaging/SVGNext-Info.plist"
    APP_EXECUTABLE_NAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$APP_INFO_TEMPLATE")"
    INCLUDE_NC7_RESOURCES=1
    INCLUDE_R141_OWNED_RESOURCES=1
    SVG_AUTHORING_RUNTIME="${BALLOON_SVG_AUTHORING_RUNTIME:-}"
    ;;
  nc7-ordinary1x-daily|nc7-ordinary1x-daily-liquid|nc7-ordinary1x-gas-product|nc7-ordinary1x-gas-product-tests)
    echo "This source profile does not have a reviewed matching bundle identity." >&2
    exit 1
    ;;
  *) echo "Unsupported BALLOONSPACE_BUILD_PROFILE: $APP_BUNDLE_PROFILE" >&2; exit 1 ;;
esac
if [[ ! "$BUILD_JOBS" =~ ^[1-9][0-9]*$ ]]; then
  echo "BALLOON_BUILD_JOBS必须是正整数，当前值：$BUILD_JOBS" >&2
  exit 1
fi
# 正式包的文件名带版本号（需求方2026-09-20定案）：每出一个新版本就是`build/BalloonSpace-<版本>.app`
# 一个新目录，旧版本原地留着供对比，不再被覆盖。版本号取`packaging/Info.plist`的
# CFBundleShortVersionString，所以改版本只需要改那一处，脚本跟着走。
# dev变体不带版本号：它是离屏出图与跑基准用的一次性包，留历史没有意义。
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_INFO_TEMPLATE" 2>/dev/null || true)"
BUNDLE_IDENTIFIER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$APP_INFO_TEMPLATE" 2>/dev/null || true)"
BUILD_NUMBER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_INFO_TEMPLATE" 2>/dev/null || true)"
ICON_FILENAME="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIconFile' "$ROOT/packaging/Info.plist" 2>/dev/null || true)"
if [[ -z "$VERSION" || -z "$BUNDLE_IDENTIFIER" || -z "$BUILD_NUMBER" || -z "$ICON_FILENAME" ]]; then
  echo "读不出 packaging/Info.plist 的版本、build、bundle ID 或 icon 名称" >&2
  exit 1
fi
ICON_RESOURCE_NAME="$ICON_FILENAME"
if [[ "$ICON_RESOURCE_NAME" != *.icns ]]; then
  ICON_RESOURCE_NAME="$ICON_RESOURCE_NAME.icns"
fi
if [[ "$VARIANT" == "dev" ]]; then
  if [[ "$APP_BUNDLE_PROFILE" == "generic" ]]; then
    APP_FILENAME="BalloonSpaceDev.app"
  else
    APP_FILENAME="BalloonSpaceNC7DailyDev.app"
  fi
else
  if [[ "$APP_BUNDLE_PROFILE" == "generic" ]]; then
    APP_FILENAME="BalloonSpace-$VERSION.app"
  else
    APP_FILENAME="BalloonSpace-SVGNextCandidate-$VERSION.app"
  fi
fi
APP="${APP_OUTPUT_DIR:-$ROOT/build}/$APP_FILENAME"
if [[ ( "$WINDOW_CAPTURE_QA" == 1 || -n "$APP_OUTPUT_DIR" ) && ( -e "$APP" || -L "$APP" ) ]]; then
  echo "This build requires a new bundle path: $APP" >&2
  exit 1
fi
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

if [[ "$APP_BUNDLE_PROFILE" == nc7-ordinary1x-daily-svg ]]; then
  if [[ "$SVG_AUTHORING_RUNTIME" == "none" ]]; then
    if [[ -e "$RESOURCES/CustomShapeAuthoringProvider.json" || -e "$RESOURCES/CustomShapePythonRuntime" ||
          -e "$RESOURCES/CustomShapeAuthoringRuntime" ]]; then
      echo "An SVG runtime is already installed at $APP. Use BALLOON_BUILD_OUTPUT_DIR for a fresh opt-out build." >&2
      exit 1
    fi
    # Explicit opt-out for local test builds: everything except SVG shape generation.
    echo "WARNING: packaging without the SVG authoring runtime; custom shape generation will be unavailable." >&2
    SVG_AUTHORING_RUNTIME=""
  elif [[ -z "$SVG_AUTHORING_RUNTIME" ]]; then
    SVG_RUNTIME_STAGE="$(mktemp -d "${TMPDIR:-/tmp}/balloonspace-svg-runtime.XXXXXXXX")/stage"
    if ! python3 "$ROOT/scripts/package_svg_python_runtime.py" --output "$SVG_RUNTIME_STAGE" ||
       ! python3 "$ROOT/scripts/package_svg_python_runtime.py" --output "$SVG_RUNTIME_STAGE" --probe-existing; then
      echo "Could not stage the pinned SVG authoring runtime. Set BALLOON_SVG_AUTHORING_RUNTIME to a verified staged runtime." >&2
      exit 1
    fi
    SVG_AUTHORING_RUNTIME="$SVG_RUNTIME_STAGE/CustomShapePythonRuntime"
  else
    if [[ ! -d "$SVG_AUTHORING_RUNTIME" ]]; then
      echo "BALLOON_SVG_AUTHORING_RUNTIME must point to a staged CustomShapePythonRuntime directory." >&2
      exit 1
    fi
    SVG_AUTHORING_RUNTIME="$(cd -- "$SVG_AUTHORING_RUNTIME" && pwd -P)"
    if ! python3 "$ROOT/scripts/package_svg_python_runtime.py" --output "$SVG_AUTHORING_RUNTIME" --verify-runtime; then
      echo "BALLOON_SVG_AUTHORING_RUNTIME must point to a verified staged CustomShapePythonRuntime directory." >&2
      exit 1
    fi
  fi
fi

cd "$ROOT"
# With only Command Line Tools installed, the macOS 27 SDK declares SwiftUI
# @State as a macro whose plugin ships with Xcode only, so the app cannot
# compile. Fall back to the CLT's macOS 26 SDK (product minimum is 26.0).
if [[ -z "${SDKROOT:-}" && "$(xcode-select -p 2>/dev/null)" == */CommandLineTools ]]; then
  CLT_SDK26="$(xcode-select -p)/SDKs/MacOSX26.sdk"
  [[ -d "$CLT_SDK26" ]] && export SDKROOT="$CLT_SDK26" && echo "SDK: $SDKROOT"
fi
# dev 变体用独立的构建目录（决策175）：`swift test` 与 `swift build` 抢同一个scratch锁，
# 边跑测试边打 dev 包会把测试进程打断（实测被 SIGTERM 杀在 50/217）。
# BALLOON_SWIFTPM_SCRATCH_PATH puts build intermediates elsewhere (e.g. the system
# temp folder, per the user's 2026-12-02 instruction); free space is still checked.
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
if [[ "$APP_BUNDLE_PROFILE" == nc7-ordinary1x-daily-svg && ! -x "$BIN_DIR/balloonctl" ]]; then
  echo "Build failed: the SVG candidate requires its balloonctl companion." >&2
  exit 1
fi

# 旧实例还活着时不能覆盖它正在执行的二进制：覆盖并重签之后进程会卡在退出流程里（本机实测，2026-09-16）。
# 先请它自己退出，等不到就报错让人工处理，不强杀。
# 只看本次要覆盖的那一个包：版本化命名之后，需求方开着别的版本对比是正常的，不该被打断。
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
# balloonctl一起放进包里：用户直接使用bundle内的CLI，不依赖开发缓存路径。
if [[ -x "$BIN_DIR/balloonctl" ]]; then
  cp "$BIN_DIR/balloonctl" "$MACOS/balloonctl"
fi
cp "$APP_INFO_TEMPLATE" "$CONTENTS/Info.plist"
if [[ "$APP_BUNDLE_PROFILE" != "generic" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" "$CONTENTS/Info.plist"
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $BUILD_NUMBER" "$CONTENTS/Info.plist"
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string $ICON_FILENAME" "$CONTENTS/Info.plist"
fi
chmod +x "$MACOS/$APP_EXECUTABLE_NAME"

# Required runtime resources are preflighted and copied by one fail-closed helper.
bash "$ROOT/scripts/package_resources.sh" "$ROOT" "$RESOURCES" "$ICON_FILENAME" "$INCLUDE_NC7_RESOURCES" "$INCLUDE_R141_OWNED_RESOURCES" "$SVG_AUTHORING_RUNTIME"

GIT_REVISION="$(git rev-parse --short HEAD 2>/dev/null || printf 'uncommitted')"
if RELEASE_INPUT_STATUS="$(git -C "$ROOT" status --porcelain --untracked-files=all -- \
  Package.swift Package.resolved packaging/Info.plist packaging/SVGNext-Info.plist packaging/liquid/build-profile.json scripts/build_app.sh \
  scripts/package_resources.sh Sources Resources/meshes Resources/NC7 Resources/R141Owned Resources/MenuBar \
  packaging/svg-next packaging/liquid/Resources scripts/package_svg_python_runtime.py \
  "Resources/$ICON_RESOURCE_NAME" 2>/dev/null)"; then
  if [[ -z "$RELEASE_INPUT_STATUS" ]]; then
    SOURCE_TREE_STATE="clean"
  else
    SOURCE_TREE_STATE="dirty"
  fi
else
  SOURCE_TREE_STATE="unknown"
fi
RELEASE_INPUTS_SHA256="$(python3 - "$ROOT" "$APP_INFO_TEMPLATE" "$ICON_RESOURCE_NAME" \
  "$INCLUDE_NC7_RESOURCES" "$INCLUDE_R141_OWNED_RESOURCES" "$SVG_AUTHORING_RUNTIME" <<'PY'
import hashlib
import os
from pathlib import Path
import sys

root = Path(sys.argv[1])
info = Path(sys.argv[2])
icon, include_nc7, include_r141, svg_runtime = sys.argv[3:]
files = {root / "Package.swift", root / "Package.resolved", root / "packaging/Info.plist", info,
         root / "packaging/liquid/build-profile.json", root / "scripts/build_app.sh",
         root / "scripts/package_resources.sh", root / "Resources" / icon}
directories = ["Sources", "Resources/meshes", "Resources/MenuBar"]
if include_nc7 == "1":
    directories.append("Resources/NC7")
if include_r141 == "1":
    directories.append("Resources/R141Owned")
if svg_runtime:
    files.add(root / "scripts/package_svg_python_runtime.py")
    directories.extend(["packaging/svg-next", "packaging/liquid/Resources"])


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
printf 'revision=%s\nbuilt_at=%s\nconfiguration=%s\nbuild_jobs=%s\nmodule_testability=%s\nbundle_profile=%s\nswiftpm_cache_variant=%s\nnc7_resources=%s\nr141_owned_resources=%s\n' \
  "$GIT_REVISION" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$CONFIGURATION" "$BUILD_JOBS" "$ENABLE_MODULE_TESTABILITY" "$APP_BUNDLE_PROFILE" "$BUILD_CACHE_VARIANT" "$INCLUDE_NC7_RESOURCES" "$INCLUDE_R141_OWNED_RESOURCES" \
  > "$RESOURCES/BuildInfo.txt"
printf 'bundle_identifier=%s\nversion=%s\nbuild=%s\nsource_tree_state=%s\nrelease_inputs_sha256=%s\n' \
  "$BUNDLE_IDENTIFIER" "$VERSION" "$BUILD_NUMBER" "$SOURCE_TREE_STATE" "$RELEASE_INPUTS_SHA256" \
  >> "$RESOURCES/BuildInfo.txt"
if [[ "$WINDOW_CAPTURE_QA" == 1 ]]; then
  printf 'window_capture_qa=1\n' >> "$RESOURCES/BuildInfo.txt"
fi

# 复制进bundle并改过Info.plist后必须重新做ad hoc签名，否则taskgated会以「Code Signature Invalid」杀掉进程
# 指定按bundle identifier匹配的designated requirement：ad hoc签名默认按cdhash匹配，每次重建都会让「辅助功能」授权失效
SIGN_NESTED=(--deep)
# The pinned authoring runtime contains already signed binaries. Re-signing them
# would change the bytes authenticated by the provider catalog.
if [[ -n "$SVG_AUTHORING_RUNTIME" ]]; then SIGN_NESTED=(); fi
codesign --force ${SIGN_NESTED[@]+"${SIGN_NESTED[@]}"} --sign - --identifier "$BUNDLE_IDENTIFIER" \
  --requirements "=designated => identifier \"$BUNDLE_IDENTIFIER\"" "$APP" >/dev/null 2>&1 || { echo "codesign failed" >&2; exit 1; }

if [[ ! -x "$MACOS/$APP_EXECUTABLE_NAME" ]]; then
  echo "Packaging failed: bundle executable is not runnable." >&2
  exit 1
fi

echo "Built: $APP"
echo "Version: $VERSION (build $BUILD_NUMBER)"
echo "Executable: $MACOS/$APP_EXECUTABLE_NAME"
echo "Revision: $GIT_REVISION"
echo "Build jobs: $BUILD_JOBS"
