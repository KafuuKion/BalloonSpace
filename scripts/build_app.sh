#!/bin/bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
CONFIGURATION="${1:-debug}"
APP="$ROOT/build/BalloonBoard.app"
CONTENTS="$APP/Contents"
MACOS="$CONTENTS/MacOS"
RESOURCES="$CONTENTS/Resources"

cd "$ROOT"
swift build --disable-sandbox -c "$CONFIGURATION"
BIN_DIR="$(swift build --disable-sandbox -c "$CONFIGURATION" --show-bin-path)"
EXECUTABLE="$BIN_DIR/BalloonBoard"

if [[ ! -x "$EXECUTABLE" ]]; then
  echo "Build failed: executable not found at $EXECUTABLE" >&2
  exit 1
fi

mkdir -p "$MACOS" "$RESOURCES"
cp "$EXECUTABLE" "$MACOS/BalloonBoard"
cp "$ROOT/packaging/Info.plist" "$CONTENTS/Info.plist"
chmod +x "$MACOS/BalloonBoard"

# 资产（P3接入：启动时读meshes/*.balloonmesh按形状出生并建渲染网格）
if [[ -d "$ROOT/Resources/meshes" ]]; then
  mkdir -p "$RESOURCES/meshes"
  cp "$ROOT"/Resources/meshes/*.balloonmesh "$RESOURCES/meshes/" 2>/dev/null || true
fi

GIT_REVISION="$(git rev-parse --short HEAD 2>/dev/null || printf 'uncommitted')"
printf 'revision=%s\nbuilt_at=%s\nconfiguration=%s\n' \
  "$GIT_REVISION" "$(date -u +%Y-%m-%dT%H:%M:%SZ)" "$CONFIGURATION" \
  > "$RESOURCES/BuildInfo.txt"

# 复制进bundle并改过Info.plist后必须重新做ad hoc签名，否则taskgated会以「Code Signature Invalid」杀掉进程
# 指定按bundle identifier匹配的designated requirement：ad hoc签名默认按cdhash匹配，每次重建都会让「辅助功能」授权失效
codesign --force --deep --sign - --identifier dev.kion.balloonboard \
  --requirements '=designated => identifier "dev.kion.balloonboard"' "$APP" >/dev/null 2>&1 || { echo "codesign failed" >&2; exit 1; }

if [[ ! -x "$MACOS/BalloonBoard" ]]; then
  echo "Packaging failed: bundle executable is not runnable." >&2
  exit 1
fi

echo "Built: $APP"
echo "Executable: $MACOS/BalloonBoard"
echo "Revision: $GIT_REVISION"
