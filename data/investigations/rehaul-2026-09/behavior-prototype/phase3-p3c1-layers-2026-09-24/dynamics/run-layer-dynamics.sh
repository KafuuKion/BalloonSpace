#!/bin/bash
# P3-C1 layer dynamics (task P3-C1-LD, design C.4 CD1 side by side and stacked, and the two runs of the task; mu = 0,
# friction is another track).
# Kernel.swift, World.swift and P3ContactMath.swift come from SOURCE_COMMIT; single-threaded Accelerate. Every run writes
# results-<run>.ndjson frame by frame (header, one record per frame, summary last) and run-<run>.log.
# Usage: SOURCE_COMMIT=<commit> run-layer-dynamics.sh [run ...]   (default: all runs)
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/phase3-p3c1-layers-2026-09-24/dynamics"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT to the code commit}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3c1/dynamics-$SOURCE_COMMIT"
mkdir -p "$SCRATCH/module-cache"
for file in Kernel.swift World.swift P3ContactMath.swift PortableSparseCholesky.swift; do
  git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/$file" > "$SCRATCH/$file"
done
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel.swift" "$SCRATCH/PortableSparseCholesky.swift" "$SCRATCH/P3ContactMath.swift" "$SCRATCH/World.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$OUTPUT/LayerDynamicsMain.swift" -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/layer-dynamics"

export VECLIB_MAXIMUM_THREADS=1
RUNS=("$@")
if [ ${#RUNS[@]} -eq 0 ]; then RUNS=(rejoin-free rejoin-ground exclude-rejoin rejoin-stacked-30 rejoin-stacked-10 rejoin-stacked-3); fi
for run in "${RUNS[@]}"; do
  "$SCRATCH/layer-dynamics" --assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
    --output "$OUTPUT/results-$run.ndjson" --task "P3-C1-LD" --commit "$SOURCE_COMMIT" --mode "$run" > "$OUTPUT/run-$run.log"
  echo "$run: $(tail -1 "$OUTPUT/run-$run.log")"
done
