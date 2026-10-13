#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIGURATION="${1:-debug}"
# 第二个参数给 dev 时打到另一个包名（决策168）：需求方常常正开着 build/BalloonSpace.app 在验收，
# 而离屏出图、跑基准这些只需要一个能跑的包。打到 BalloonSpaceDev.app 就不会碰他那一份，
# 也不必为了出一张图去结束他的实例。
VARIANT="${2:-}"
BUILD_JOBS="${BALLOON_BUILD_JOBS:-2}"
# The generic bundle uses packaging/Info.plist and its ordinary namespace.
# A DAILY source profile needs its matching catalog and dedicated bundle recipe.
case "${BALLOONSPACE_BUILD_PROFILE:-}" in
  nc7-ordinary1x-daily|nc7-ordinary1x-gas-product|nc7-ordinary1x-gas-product-tests)
    echo "该DAILY源码profile需要匹配的专用打包入口；普通build_app.sh不能生成其bundle。" >&2
    exit 1
    ;;
esac
if [[ ! "$BUILD_JOBS" =~ ^[1-9][0-9]*$ ]]; then
  echo "BALLOON_BUILD_JOBS必须是正整数，当前值：$BUILD_JOBS" >&2
  exit 1
fi
# 正式包的文件名带版本号（需求方2026-09-20定案）：每出一个新版本就是`build/BalloonSpace-<版本>.app`
# 一个新目录，旧版本原地留着供对比，不再被覆盖。版本号取`packaging/Info.plist`的
# CFBundleShortVersionString，所以改版本只需要改那一处，脚本跟着走。
# dev变体不带版本号：它是离屏出图与跑基准用的一次性包，留历史没有意义。
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$ROOT/packaging/Info.plist" 2>/dev/null || true)"
BUNDLE_IDENTIFIER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$ROOT/packaging/Info.plist" 2>/dev/null || true)"
BUILD_NUMBER="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$ROOT/packaging/Info.plist" 2>/dev/null || true)"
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
  APP="$ROOT/build/BalloonSpaceDev.app"
else
  APP="$ROOT/build/BalloonSpace-$VERSION.app"
fi
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

cd "$ROOT"
# dev 变体用独立的构建目录（决策175）：`swift test` 与 `swift build` 抢同一个 `.build` 锁，
# 边跑测试边打 dev 包会把测试进程打断（实测被 SIGTERM 杀在 50/217）。
SCRATCH_ARGS=()
if [[ "$VARIANT" == "dev" ]]; then
  SCRATCH_ARGS=(--scratch-path "$ROOT/.build-dev")
fi
# `${SCRATCH_ARGS[@]+"${SCRATCH_ARGS[@]}"}` 而不是 `"${SCRATCH_ARGS[@]}"`：系统自带的 /bin/bash 是 3.2，
# 在 `set -u` 下展开空数组会报 unbound variable（bash 4.4 起才修），需求方直接跑 `scripts/build_app.sh release`
# 走的就是 /bin/bash（2026-09-18 收尾时实测踩到）。
echo "Build jobs: $BUILD_JOBS (BALLOON_BUILD_JOBS)"
swift build --jobs "$BUILD_JOBS" --disable-sandbox -c "$CONFIGURATION" ${SCRATCH_ARGS[@]+"${SCRATCH_ARGS[@]}"}
BIN_DIR="$(swift build --jobs "$BUILD_JOBS" --disable-sandbox -c "$CONFIGURATION" ${SCRATCH_ARGS[@]+"${SCRATCH_ARGS[@]}"} --show-bin-path)"
EXECUTABLE="$BIN_DIR/BalloonSpace"

if [[ ! -x "$EXECUTABLE" ]]; then
  echo "Build failed: executable not found at $EXECUTABLE" >&2
  exit 1
fi

# 旧实例还活着时不能覆盖它正在执行的二进制：覆盖并重签之后进程会卡在退出流程里（本机实测，2026-09-16）。
# 先请它自己退出，等不到就报错让人工处理，不强杀。
# 只看本次要覆盖的那一个包：版本化命名之后，需求方开着别的版本对比是正常的，不该被打断。
APP_PROCESS="$(basename "$APP")/Contents/MacOS/BalloonSpace"
if [[ "$VARIANT" != "dev" ]] && pgrep -f "$APP_PROCESS" >/dev/null 2>&1; then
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

mkdir -p "$MACOS" "$RESOURCES"
cp "$EXECUTABLE" "$MACOS/BalloonSpace"
# balloonctl一起放进包里：它是独立的可执行目标，不放进来的话用户得记住`.build/release/`那个路径
if [[ -x "$BIN_DIR/balloonctl" ]]; then
  cp "$BIN_DIR/balloonctl" "$MACOS/balloonctl"
fi
cp "$ROOT/packaging/Info.plist" "$CONTENTS/Info.plist"
chmod +x "$MACOS/BalloonSpace"

# Required runtime resources are preflighted and copied by one fail-closed helper.
bash "$ROOT/scripts/package_resources.sh" "$ROOT" "$RESOURCES" "$ICON_FILENAME"

GIT_REVISION="$(git rev-parse --short HEAD 2>/dev/null || printf 'uncommitted')"
if RELEASE_INPUT_STATUS="$(git -C "$ROOT" status --porcelain --untracked-files=all -- \
  Package.swift Package.resolved packaging/Info.plist scripts/build_app.sh \
  scripts/package_resources.sh Sources Resources/meshes Resources/MenuBar \
  "Resources/$ICON_RESOURCE_NAME" 2>/dev/null)"; then
  if [[ -z "$RELEASE_INPUT_STATUS" ]]; then
    SOURCE_TREE_STATE="clean"
  else
    SOURCE_TREE_STATE="dirty"
  fi
else
  SOURCE_TREE_STATE="unknown"
fi
RELEASE_INPUTS_SHA256="$(
  {
    printf '%s\n' "$ROOT/Package.swift" "$ROOT/packaging/Info.plist" \
      "$ROOT/scripts/build_app.sh" "$ROOT/scripts/package_resources.sh" \
      "$ROOT/Package.resolved" "$ROOT/Resources/$ICON_RESOURCE_NAME"
    for source_dir in "$ROOT/Sources" "$ROOT/Resources/meshes" "$ROOT/Resources/MenuBar"; do
      if [[ -d "$source_dir" ]]; then
        find "$source_dir" -type f
      fi
    done
  } | LC_ALL=C sort -u | while IFS= read -r source_file; do
    [[ -f "$source_file" && ! -L "$source_file" ]] || continue
    source_relative="${source_file#"$ROOT"/}"
    source_hash="$(shasum -a 256 "$source_file" | awk '{print $1}')"
    printf '%s\t%s\n' "$source_relative" "$source_hash"
  done | shasum -a 256 | awk '{print $1}'
)"
if [[ ! "$RELEASE_INPUTS_SHA256" =~ ^[0-9a-f]{64}$ ]]; then
  echo "Could not compute release input fingerprint" >&2
  exit 1
fi
printf 'revision=%s\nbuilt_at=%s\nconfiguration=%s\nbuild_jobs=%s\n' \
  "$GIT_REVISION" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$CONFIGURATION" "$BUILD_JOBS" \
  > "$RESOURCES/BuildInfo.txt"
printf 'bundle_identifier=%s\nversion=%s\nbuild=%s\nsource_tree_state=%s\nrelease_inputs_sha256=%s\n' \
  "$BUNDLE_IDENTIFIER" "$VERSION" "$BUILD_NUMBER" "$SOURCE_TREE_STATE" "$RELEASE_INPUTS_SHA256" \
  >> "$RESOURCES/BuildInfo.txt"

# 复制进bundle并改过Info.plist后必须重新做ad hoc签名，否则taskgated会以「Code Signature Invalid」杀掉进程
# 指定按bundle identifier匹配的designated requirement：ad hoc签名默认按cdhash匹配，每次重建都会让「辅助功能」授权失效
codesign --force --deep --sign - --identifier "$BUNDLE_IDENTIFIER" \
  --requirements "=designated => identifier \"$BUNDLE_IDENTIFIER\"" "$APP" >/dev/null 2>&1 || { echo "codesign failed" >&2; exit 1; }

if [[ ! -x "$MACOS/BalloonSpace" ]]; then
  echo "Packaging failed: bundle executable is not runnable." >&2
  exit 1
fi

echo "Built: $APP"
echo "Version: $VERSION (build $BUILD_NUMBER)"
echo "Executable: $MACOS/BalloonSpace"
echo "Revision: $GIT_REVISION"
echo "Build jobs: $BUILD_JOBS"
