#!/bin/bash
# Round-neck batch (RN-2026-09-25): videos of the inflate-round sequences (record.sh), copied from
# preview-2026-09-25/render.sh. Builds BalloonCore and BalloonMeshKit from Sources/ as static libraries, compiles the
# unmodified BalloonSpace target sources (all but main.swift) with RNRenderMain.swift into an offscreen driver (frames from
# BalloonRenderer.render(texture:), piped to ffmpeg; no window), then
#   rn-<combo>-inflate.mp4          the candidate alone (1280 wide)
#   compare-inflate-round.mp4       current SSF-Q67 round (left) and the candidate (right), 960 wide each, same camera
# The labels under the bodies are the round-neck reading (neck-sections/<tag>.json, neck_sections.py). The script refuses
# to run while Sources/ differs from HEAD unless ALLOW_DIRTY_SOURCES=1. Render logs go to logs/.
# Usage: [SEQ_DIR=<dir>] [COMBO=B1-L17] [ALLOW_DIRTY_SOURCES=1] render.sh
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
HERE="$PROTOTYPE/round-neck-2026-09-25/dynamics"
OUT="$PROTOTYPE/round-neck-2026-09-25/videos"
COMBO="${COMBO:-B1-L17}"
if [ -n "$(git -C "$ROOT" status --porcelain -- Sources)" ] && [ "${ALLOW_DIRTY_SOURCES:-0}" != 1 ]; then
  echo "Sources/ has uncommitted changes; commit them or set ALLOW_DIRTY_SOURCES=1" >&2
  exit 1
fi
content_hash() { (cd "$ROOT" && shasum -a 256 "$@" | shasum -a 256 | cut -c1-16); }
LIB_FILES=()
for f in "$ROOT"/Sources/BalloonCore/*.swift "$ROOT"/Sources/BalloonMeshKit/*.swift; do LIB_FILES+=("${f#"$ROOT"/}"); done
APP_SOURCES=()
for f in "$ROOT"/Sources/BalloonSpace/*.swift; do [ "$(basename "$f")" = main.swift ] || APP_SOURCES+=("$f"); done
DRIVER_FILES=()
for f in "${APP_SOURCES[@]}" "$HERE/RNRenderMain.swift"; do DRIVER_FILES+=("${f#"$ROOT"/}"); done
BUILD="${TMPDIR:-/tmp}/rn-2026-09-25/product-$(content_hash "${LIB_FILES[@]}")"
DRIVER="$BUILD/rnrender-$(content_hash "${DRIVER_FILES[@]}")"
SEQ_DIR="${SEQ_DIR:-${TMPDIR:-/tmp}/rn-2026-09-25/seq}"
FFMPEG=/opt/homebrew/bin/ffmpeg
mkdir -p "$BUILD/mc" "$OUT" "$HERE/logs"

if [ ! -f "$BUILD/libBalloonMeshKit.a" ]; then
  swiftc -O -swift-version 5 -parse-as-library -emit-library -static -emit-module -module-name BalloonCore \
    -emit-module-path "$BUILD/BalloonCore.swiftmodule" -o "$BUILD/libBalloonCore.a" "$ROOT"/Sources/BalloonCore/*.swift \
    -module-cache-path "$BUILD/mc" 2> "$BUILD/core.log"
  swiftc -O -swift-version 5 -parse-as-library -emit-library -static -emit-module -module-name BalloonMeshKit -I "$BUILD" \
    -emit-module-path "$BUILD/BalloonMeshKit.swiftmodule" -o "$BUILD/libBalloonMeshKit.a" "$ROOT"/Sources/BalloonMeshKit/*.swift \
    -module-cache-path "$BUILD/mc" 2> "$BUILD/meshkit.log"
fi
if [ ! -x "$DRIVER" ]; then
  swiftc -O -swift-version 5 -parse-as-library -module-name PreviewDriver -I "$BUILD" -L "$BUILD" -lBalloonCore -lBalloonMeshKit \
    "${APP_SOURCES[@]}" "$HERE/RNRenderMain.swift" -module-cache-path "$BUILD/mc" -o "$DRIVER.tmp" 2> "$BUILD/driver.log" \
    || { grep -E "error" "$BUILD/driver.log" | head -20; exit 1; }
  mv "$DRIVER.tmp" "$DRIVER"
fi
echo "product build $BUILD, driver $DRIVER"

render() {  # tag assets mass sections width crf out label
  "$DRIVER" render --assets "$2" --mass-dir "$3" --seq "$SEQ_DIR/rn-$1" --neck-sections "$4" --out "$7" --width "$5" --crf "$6" \
    --label "$8" | tee "$SEQ_DIR/render-rn-$1-$5.log" | tail -2
  grep -v BalloonRenderMesh "$SEQ_DIR/render-rn-$1-$5.log" > "$HERE/logs/render-rn-$1-$5.log"
}
CUR=("$PROTOTYPE/ssf-q67-2026-09-25/assets" "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" "$HERE/neck-sections/current.json")
NEW=("$PROTOTYPE/round-neck-2026-09-25/assets/$COMBO" "$HERE/mass/$COMBO" "$HERE/neck-sections/$COMBO.json")
render "$COMBO" "${NEW[@]}" 1280 22 "$OUT/rn-$COMBO-inflate.mp4" "新颈部候选$COMBO"
render current "${CUR[@]}" 960 25 "$SEQ_DIR/half-current.mp4" "当前SSF-Q67 round（左）"
render "$COMBO" "${NEW[@]}" 960 25 "$SEQ_DIR/half-$COMBO.mp4" "新颈部候选$COMBO（右）"
"$FFMPEG" -y -loglevel error -i "$SEQ_DIR/half-current.mp4" -i "$SEQ_DIR/half-$COMBO.mp4" \
  -filter_complex "[0:v][1:v]hstack=inputs=2:shortest=0[v]" \
  -map "[v]" -c:v libx264 -preset slow -crf 27 -pix_fmt yuv420p -movflags +faststart "$OUT/compare-inflate-round.mp4"
du -h "$OUT"/*.mp4
