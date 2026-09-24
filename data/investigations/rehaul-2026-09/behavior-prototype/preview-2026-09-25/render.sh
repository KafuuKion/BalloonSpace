#!/bin/bash
# Preview videos, second batch (task V2-PREVIEW2; copied from preview-2026-09-24 and adapted). Builds BalloonCore and BalloonMeshKit from Sources/ as static libraries, compiles the
# unmodified BalloonSpace target sources (all but main.swift) with SequenceRenderMain.swift into an offscreen driver, then
#   v2-<scene>.mp4        from the 2.x sequences recorded by record-v2.sh (SEQ_DIR)
#   legacy-<scene>.mp4    the closest 1.x equivalent live on the product 1.x PhysicsWorld (half width, for the comparison;
#                         its per-frame vertices and gas readings go to SEQ_DIR/legacy-<scene>.ndjson for analyze.py)
#   compare-<scene>.mp4   2.x (left) and 1.x (right) side by side, same scene script and camera
# Nothing opens a window: frames come from BalloonRenderer.render(texture:) and are piped to ffmpeg.
# The build is keyed on the SHA-256 of the files it compiles (working tree), so an edit always rebuilds; the script
# refuses to run while Sources/ differs from HEAD (the videos claim unmodified product code) unless ALLOW_DIRTY_SOURCES=1.
# The legacy command exits with status 3 when the derivation check (chamber lambda and shape, throat shape) is outside its
# tolerance, the render command with status 3 when the 2.x self-check fails (pipefail stops here). The render logs are
# copied to OUT_DIR/logs (the evidence the README cites), next to the manifests record-v2.sh copies to sequences/.
# Usage: [SEQ_DIR=<dir>] [OUT_DIR=<dir>] [ALLOW_DIRTY_SOURCES=1] render.sh [v2 scene ...] [--compare scene ...]
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
HERE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype/preview-2026-09-25"
V2_ASSETS="${V2_ASSETS:-$ROOT/data/investigations/rehaul-2026-09/behavior-prototype/ssf-q67-2026-09-25/assets}"
if [ -n "$(git -C "$ROOT" status --porcelain -- Sources)" ] && [ "${ALLOW_DIRTY_SOURCES:-0}" != 1 ]; then
  echo "Sources/ has uncommitted changes; commit them or set ALLOW_DIRTY_SOURCES=1" >&2
  git -C "$ROOT" status --short -- Sources >&2
  exit 1
fi
content_hash() { (cd "$ROOT" && shasum -a 256 "$@" | shasum -a 256 | cut -c1-16); }
LIB_FILES=()
for f in "$ROOT"/Sources/BalloonCore/*.swift "$ROOT"/Sources/BalloonMeshKit/*.swift; do LIB_FILES+=("${f#"$ROOT"/}"); done
APP_SOURCES=()
for f in "$ROOT"/Sources/BalloonSpace/*.swift; do [ "$(basename "$f")" = main.swift ] || APP_SOURCES+=("$f"); done
DRIVER_FILES=()
for f in "${APP_SOURCES[@]}" "$HERE/SequenceRenderMain.swift"; do DRIVER_FILES+=("${f#"$ROOT"/}"); done
BUILD="${TMPDIR:-/tmp}/bs-preview-2026-09-25/product-$(content_hash "${LIB_FILES[@]}")"
DRIVER="$BUILD/seqrender-$(content_hash "${DRIVER_FILES[@]}")"
SEQ_DIR="${SEQ_DIR:-${TMPDIR:-/tmp}/bs-preview-2026-09-25/seq}"
OUT_DIR="${OUT_DIR:-$HERE}"
MASS_DIR="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype/world-contact-phase2-2026-09-23/mass"
FFMPEG=/opt/homebrew/bin/ffmpeg
mkdir -p "$BUILD/mc" "$OUT_DIR/logs"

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
    "${APP_SOURCES[@]}" "$HERE/SequenceRenderMain.swift" -module-cache-path "$BUILD/mc" -o "$DRIVER.tmp" 2> "$BUILD/driver.log" \
    || { grep -E "error" "$BUILD/driver.log" | head -20; exit 1; }
  mv "$DRIVER.tmp" "$DRIVER"
fi
echo "product build $BUILD, driver $DRIVER"

V2=()
COMPARE=()
mode=v2
for arg in "$@"; do
  if [ "$arg" = --compare ]; then mode=compare; continue; fi
  if [ "$mode" = v2 ]; then V2+=("$arg"); else COMPARE+=("$arg"); fi
done
[ $# -gt 0 ] || { V2=(squeeze squeeze-mu0 squeeze-max inflate); COMPARE=(squeeze squeeze-max inflate); }

for scene in ${V2[@]+"${V2[@]}"}; do
  width=1280
  crf=20
  [ "$scene" = inflate ] && crf=26
  "$DRIVER" render --assets "$V2_ASSETS" --mass-dir "$MASS_DIR" --seq "$SEQ_DIR/v2-$scene" --out "$OUT_DIR/v2-$scene.mp4" \
    --width "$width" --crf "$crf" | tee "$SEQ_DIR/render-v2-$scene.log" | tail -1
  grep -v BalloonRenderMesh "$SEQ_DIR/render-v2-$scene.log" > "$OUT_DIR/logs/render-v2-$scene.log"
done
for scene in ${COMPARE[@]+"${COMPARE[@]}"}; do
  width=960
  "$DRIVER" render --assets "$V2_ASSETS" --mass-dir "$MASS_DIR" --seq "$SEQ_DIR/v2-$scene" --out "$SEQ_DIR/half-v2-$scene.mp4" \
    --width "$width" --label "2.x data原型（左）" > "$SEQ_DIR/render-half-v2-$scene.log"
  "$DRIVER" legacy --assets "$ROOT/Resources/meshes" --scene "$scene" --out "$SEQ_DIR/half-legacy-$scene.mp4" --width "$width" \
    --label "1.x legacy（右）" --dump "$SEQ_DIR/legacy-$scene.ndjson" | tee "$SEQ_DIR/render-legacy-$scene.log" | tail -2
  grep -v BalloonRenderMesh "$SEQ_DIR/render-legacy-$scene.log" > "$OUT_DIR/logs/render-legacy-$scene.log"
  stack=hstack
  crf=25
  [ "$scene" = inflate ] && crf=29
  # If one half ends first (a stopped 2.x run), it holds its last frame (framesync repeats it) until the other ends.
  "$FFMPEG" -y -loglevel error -i "$SEQ_DIR/half-v2-$scene.mp4" -i "$SEQ_DIR/half-legacy-$scene.mp4" \
    -filter_complex "[0:v][1:v]$stack=inputs=2:shortest=0[v]" \
    -map "[v]" -c:v libx264 -preset slow -crf "$crf" -pix_fmt yuv420p -movflags +faststart "$OUT_DIR/compare-$scene.mp4"
  echo "compare-$scene: $(du -h "$OUT_DIR/compare-$scene.mp4" | cut -f1)"
done
