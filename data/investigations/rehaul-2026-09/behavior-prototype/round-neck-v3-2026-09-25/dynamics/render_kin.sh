#!/bin/bash
# RN3-2026-09-25 (copy of the v2 script): kinematic front preview of the v3 round (keyframe interpolation, NOT physics). Writes the frames with
# scripts/kinematic_v3.py, builds BalloonCore and BalloonMeshKit from Sources/ as static libraries and the unmodified
# BalloonSpace target sources (all but main.swift) with KinRenderMain.swift into an offscreen driver (product
# BalloonRenderer.render(texture:), frames piped to ffmpeg; no window), then
#   videos/round-v3-kinematic-front.mp4     three timelines side by side (1920 wide)
#   videos/stills/still-t*.png               the key instants (manifest stills)
#   videos/round-v3-kinematic-stills.png     the stills tiled (ffmpeg)
# Refuses to run while Sources/ differs from HEAD unless ALLOW_DIRTY_SOURCES=1. Intermediate files in $TMPDIR/rn3-kin.
set -euo pipefail
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
HERE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v3-2026-09-25"
OUT="$HERE/videos"
if [ -n "$(git -C "$ROOT" status --porcelain -- Sources)" ] && [ "${ALLOW_DIRTY_SOURCES:-0}" != 1 ]; then
  echo "Sources/ has uncommitted changes; commit them or set ALLOW_DIRTY_SOURCES=1" >&2
  exit 1
fi
WORK="${TMPDIR:-/tmp}/rn3-kin"
content_hash() { (cd "$ROOT" && shasum -a 256 "$@" | shasum -a 256 | cut -c1-16); }
LIB_FILES=()
for f in "$ROOT"/Sources/BalloonCore/*.swift "$ROOT"/Sources/BalloonMeshKit/*.swift; do LIB_FILES+=("${f#"$ROOT"/}"); done
APP_SOURCES=()
for f in "$ROOT"/Sources/BalloonSpace/*.swift; do [ "$(basename "$f")" = main.swift ] || APP_SOURCES+=("$f"); done
DRIVER_FILES=()
for f in "${APP_SOURCES[@]}" "$HERE/dynamics/KinRenderMain.swift"; do DRIVER_FILES+=("${f#"$ROOT"/}"); done
BUILD="$WORK/product-$(content_hash "${LIB_FILES[@]}")"
DRIVER="$BUILD/kinrender-$(content_hash "${DRIVER_FILES[@]}")"
FFMPEG=/opt/homebrew/bin/ffmpeg
mkdir -p "$BUILD/mc" "$OUT/stills" "$HERE/dynamics/logs" "$WORK/assets"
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
    "${APP_SOURCES[@]}" "$HERE/dynamics/KinRenderMain.swift" -module-cache-path "$BUILD/mc" -o "$DRIVER.tmp" 2> "$BUILD/driver.log" \
    || { grep -E "error" "$BUILD/driver.log" | head -20; exit 1; }
  mv "$DRIVER.tmp" "$DRIVER"
fi
python3 "$HERE/scripts/kinematic_v3.py" --out "$WORK/seq"
cp "$WORK/seq/checks.json" "$HERE/results/kinematic-checks.json"
cp "$WORK/seq/fronts.json" "$HERE/results/kinematic-fronts.json"
cp "$WORK/seq/kin.json" "$HERE/dynamics/kin-manifest.json"
cp "$HERE/assets/round-v3/round.balloonmesh" "$WORK/assets/round.balloonmesh"
rm -f "$OUT"/stills/still-t*.png
"$DRIVER" kin --assets "$WORK/assets" --kin "$WORK/seq/kin" --out "$OUT/round-v3-kinematic-front.mp4" --width 1920 --crf 24 \
  --stills "$OUT/stills" 2>&1 | sed -E "s/^.*(BalloonRenderMesh:)/\1/" | tee "$HERE/dynamics/logs/render-kin.log"
"$FFMPEG" -y -loglevel error -pattern_type glob -i "$OUT/stills/still-t*.png" -vf "scale=960:-1,tile=3x3" -frames:v 1 \
  "$OUT/round-v3-kinematic-stills.png"
du -h "$OUT"/*.mp4 "$OUT"/*.png
