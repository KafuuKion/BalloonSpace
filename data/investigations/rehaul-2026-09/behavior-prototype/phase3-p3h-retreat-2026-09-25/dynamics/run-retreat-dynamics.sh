#!/bin/bash
# P3-H retreat dynamics (task P3-H-DYN): builds the unchanged 1.x Sources/BalloonCore with the read-only shims
# (phase3-math-2026-09-23/gas/Oracle1xShim.swift and Oracle1xShimWorld.swift here) as a Swift 5 module, as the P3-M gas
# script does, then the runner with Kernel.swift, PortableSparseCholesky.swift, P3ContactMath.swift, P3GasMediumMath.swift,
# P3RetreatController.swift, WorldGas.swift and World.swift taken from SOURCE_COMMIT (Swift 6, -O); single-threaded
# Accelerate. Every run writes results-<run>.ndjson frame by frame (header, one record per frame, summary last) and
# run-<run>.log (the summary). Build directory: DYN_SCRATCH (default $TMPDIR/balloon-v2-p3h/dynamics-<commit>).
# Usage: SOURCE_COMMIT=<commit> run-retreat-dynamics.sh [run ...]   (default: all runs)
set -euo pipefail
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/phase3-p3h-retreat-2026-09-25/dynamics"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT to the code commit}"
SCRATCH="${DYN_SCRATCH:-${TMPDIR:-/tmp}/balloon-v2-p3h/dynamics-$SOURCE_COMMIT}"
mkdir -p "$SCRATCH/module-cache" "$SCRATCH/bc"
if [ ! -f "$SCRATCH/bc/libBalloonCore.a" ]; then
  swiftc -swift-version 5 -Onone -parse-as-library -module-name BalloonCore -emit-module \
    -emit-module-path "$SCRATCH/bc/BalloonCore.swiftmodule" -emit-library -static -o "$SCRATCH/bc/libBalloonCore.a" \
    "$ROOT"/Sources/BalloonCore/*.swift "$PROTOTYPE/phase3-math-2026-09-23/gas/Oracle1xShim.swift" "$OUTPUT/Oracle1xShimWorld.swift" \
    -module-cache-path "$SCRATCH/module-cache" > "$SCRATCH/bc/build.log" 2>&1
fi
for file in Kernel.swift PortableSparseCholesky.swift P3ContactMath.swift P3GasMediumMath.swift P3RetreatController.swift WorldGas.swift World.swift; do
  git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/$file" > "$SCRATCH/$file"
done
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel.swift" "$SCRATCH/PortableSparseCholesky.swift" "$SCRATCH/P3ContactMath.swift" "$SCRATCH/P3GasMediumMath.swift" \
  "$SCRATCH/P3RetreatController.swift" "$SCRATCH/WorldGas.swift" "$SCRATCH/World.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$OUTPUT/RetreatDynamicsMain.swift" -I "$SCRATCH/bc" -L "$SCRATCH/bc" -lBalloonCore \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/retreat-dynamics"

export VECLIB_MAXIMUM_THREADS=1
RUNS=("$@")
if [ ${#RUNS[@]} -eq 0 ]; then
  RUNS=(hd1-50 hd1-20 hd1-80 hd2-100 hd3-0 hd4-0.9 hd4-1.2 hd5-40 hd6-cover hd6-95 h4-half c4-stacked-30 c4-stacked-10 c4-stacked-3 c4-stacked-30-nodrive)
fi
for run in "${RUNS[@]}"; do
  "$SCRATCH/retreat-dynamics" --assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
    --output "$OUTPUT/results-$run.ndjson" --task "P3-H-DYN" --commit "$SOURCE_COMMIT" --mode "$run" > "$OUTPUT/run-$run.log"
  echo "$run: $(tail -c 600 "$OUTPUT/run-$run.log")"
done
