#!/bin/bash
# RN31-2026-09-25 (copy of round-neck-v3-2026-09-25/dynamics/render_kin.sh): kinematic front preview of the round v3.1
# (keyframe interpolation, NOT physics). Writes the frames with scripts/run_v31.py (four timelines (a), (b), (c-i), (c-ii)),
# builds BalloonCore and BalloonMeshKit from Sources/ as static libraries and the unmodified BalloonSpace target sources (all
# but main.swift) with KinRenderMain.swift into an offscreen driver (product BalloonRenderer.render(texture:), frames piped to
# ffmpeg; no window), then
#   videos/round-v31-kinematic-front.mp4     four timelines side by side (1920 wide)
#   videos/stills/still-t*.png                the key instants (manifest stills)
#   videos/round-v31-kinematic-stills.png     the stills tiled (ffmpeg)
# ASSET (default assets/round-v31/round.balloonmesh) and TAG (default round-v31) select the asset / output names (the F8
# comparison renders the unfixed boundaryDistance with TAG=round-v31-bdv3). Intermediate files in $TMPDIR/rn31-kin.
set -euo pipefail
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
HERE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype/round-neck-v31-2026-09-25"
OUT="$HERE/videos"
ASSET="${ASSET:-$HERE/assets/round-v31/round.balloonmesh}"
TAG="${TAG:-round-v31}"
if [ -n "$(git -C "$ROOT" status --porcelain -- Sources)" ] && [ "${ALLOW_DIRTY_SOURCES:-0}" != 1 ]; then
  echo "Sources/ has uncommitted changes; commit them or set ALLOW_DIRTY_SOURCES=1" >&2
  exit 1
fi
WORK="${TMPDIR:-/tmp}/rn31-kin"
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
mkdir -p "$BUILD/mc" "$OUT/stills" "$HERE/dynamics/logs" "$WORK/assets-$TAG"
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
if [ "${SKIP_SEQ:-0}" != 1 ]; then
  python3 "$HERE/scripts/run_v31.py" --out "$WORK/seq"
  cp "$WORK/seq/checks.json" "$HERE/results/kinematic-checks.json"
  cp "$WORK/seq/fronts.json" "$HERE/results/kinematic-fronts.json"
  cp "$WORK/seq/profiles.json" "$HERE/results/kinematic-profiles.json"
  python3 -c "import json,sys; d=json.load(open(sys.argv[1])); d.pop('progress'); d.pop('labels'); json.dump(d, open(sys.argv[2],'w'), ensure_ascii=False, indent=1)" "$WORK/seq/kin.json" "$HERE/dynamics/kin-manifest.json"
fi
rm -f "$WORK/assets-$TAG"/*.balloonmesh
cp "$ASSET" "$WORK/assets-$TAG/round.balloonmesh"
STILLS="$OUT/stills"
[ "$TAG" = round-v31 ] || STILLS="$WORK/stills-$TAG"
mkdir -p "$STILLS"
rm -f "$STILLS"/still-t*.png
"$DRIVER" kin --assets "$WORK/assets-$TAG" --kin "$WORK/seq/kin" --out "$OUT/$TAG-kinematic-front.mp4" --width 1920 --crf 24 \
  --stills "$STILLS" 2>&1 | sed -E "s/^.*(BalloonRenderMesh:)/\1/" | tee "$HERE/dynamics/logs/render-kin-$TAG.log"
if [ "$TAG" = round-v31 ]; then
  "$FFMPEG" -y -loglevel error -pattern_type glob -i "$OUT/stills/still-t*.png" -vf "scale=960:-1,tile=3x4" -frames:v 1 \
    "$OUT/round-v31-kinematic-stills.png"
fi
du -h "$OUT"/*.mp4
