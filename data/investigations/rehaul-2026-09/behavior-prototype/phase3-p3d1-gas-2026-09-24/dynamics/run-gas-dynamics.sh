#!/bin/bash
# P3-D1 gas dynamics (task P3-D1-GSD). Kernel.swift, World.swift, WorldGas.swift, P3ContactMath.swift and P3GasMediumMath.swift
# come from SOURCE_COMMIT (SOURCE_COMMIT=working-tree builds the working tree instead, for trials); single-threaded
# Accelerate. Every run writes results-<run>.ndjson line by line and run-<run>.log; analyze-gas-dynamics.py compares the cycle
# with ../oracle/cycle-1x.ndjson and writes gas-dynamics-summary.json.
# Usage: SOURCE_COMMIT=<commit> run-gas-dynamics.sh [cycle cycle8 cycle32 grab move coast]
set -euo pipefail
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/phase3-p3d1-gas-2026-09-24/dynamics"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT to the code commit}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3d1/dynamics-$SOURCE_COMMIT"
mkdir -p "$SCRATCH/module-cache"
for file in Kernel.swift World.swift WorldGas.swift P3ContactMath.swift P3GasMediumMath.swift; do
  if [ "$SOURCE_COMMIT" = working-tree ]; then cp "$PROTOTYPE/$file" "$SCRATCH/$file"
  else git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/$file" > "$SCRATCH/$file"; fi
done
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$SCRATCH/P3ContactMath.swift" "$SCRATCH/P3GasMediumMath.swift" \
  "$SCRATCH/WorldGas.swift" "$SCRATCH/World.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$OUTPUT/GasDynamicsMain.swift" -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/gas-dynamics"
export VECLIB_MAXIMUM_THREADS=1
RUNS=("$@")
if [ ${#RUNS[@]} -eq 0 ]; then RUNS=(cycle cycle8 cycle32 grab move coast); fi
for run in "${RUNS[@]}"; do
  "$SCRATCH/gas-dynamics" --mode "$run" --assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
    --output "$OUTPUT/results-$run.ndjson" --task "P3-D1-GSD" --commit "$SOURCE_COMMIT" > "$OUTPUT/run-$run.log"
  echo "$run: $(tail -1 "$OUTPUT/run-$run.log")"
done
python3 "$OUTPUT/analyze-gas-dynamics.py" "$OUTPUT" > "$OUTPUT/analyze.log"
echo "summary: $OUTPUT/gas-dynamics-summary.json"
