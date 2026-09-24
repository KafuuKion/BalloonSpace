#!/bin/bash
# Integration dynamics of P3-A, P3-C1 and P3-D1 (task P3-INTEG-ACD). World sources (Kernel, World, WorldGas,
# P3ContactMath, P3GasMediumMath) come from SOURCE_COMMIT (or the working tree with SOURCE_COMMIT=working-tree);
# single-threaded Accelerate. Runs (default all):
#   wall-round-normal, ball: the P3-B runs (GD4/GD2 wall hold, GD7/GD2 drag over a ball) with the default friction,
#     balloon slider 80 (mu 1.0) and window slider 60 (mu 0.375), by IntegrationDynamicsMain.swift (the P3-B runner with
#     friction and ledger fields); summary by the P3-B analyze-hand-dynamics.py on this directory.
#   combo: two rounds on the ground with the default friction, B inflated at the P3-D1 hold rate while grabbed, dragged
#     against A, pressed and released; summary by analyze-integration.py.
#   <run>-f0: the same run with mu = 0 (the frictionless baseline of the ledger residual and of GD2).
# Every run writes results-<run>.ndjson line by line (header with commit and task) and run-<run>.log.
# Usage: SOURCE_COMMIT=<commit> run-integration-dynamics.sh [run ...]
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/phase3-integration-acd-2026-09-24/dynamics"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT to the code commit}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-integ-acd/dynamics-$SOURCE_COMMIT"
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
  "$OUTPUT/IntegrationDynamicsMain.swift" -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/integration-dynamics"

# Q13 mapping as in the P3-A runner (slider 80 -> 1.0, 60 -> 0.375).
mu() { awk -v s="$1" 'BEGIN { f = (s > 99 ? 99 : s) / 100.0; printf "%.17g", 0.25 * f / (1.0 - f) }'; }
export VECLIB_MAXIMUM_THREADS=1 BALLOON_SPARSE_BACKEND=accelerate
RUNS=("$@")
if [ ${#RUNS[@]} -eq 0 ]; then RUNS=(wall-round-normal ball combo wall-round-normal-f0 ball-f0 combo-f0); fi
for run in "${RUNS[@]}"; do
  friction=(--balloon-mu "$(mu 80)" --window-mu "$(mu 60)")
  [[ "$run" == *-f0 ]] && friction=(--balloon-mu 0 --window-mu 0)
  case "${run%-f0}" in
    wall-round-normal) args=(--mode wall --shape round --state normal) ;;
    ball) args=(--mode ball) ;;
    combo) args=(--mode combo) ;;
    *) echo "unknown run $run"; exit 2 ;;
  esac
  "$SCRATCH/integration-dynamics" --assets "$ROOT/Resources/meshes" --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
    --output "$OUTPUT/results-$run.ndjson" --task "P3-INTEG-ACD" --commit "$SOURCE_COMMIT" \
    "${friction[@]}" "${args[@]}" > "$OUTPUT/run-$run.log"
  echo "$run: $(tail -1 "$OUTPUT/run-$run.log")"
done
python3 "$PROTOTYPE/phase3-p3b-grab-2026-09-24/dynamics/analyze-hand-dynamics.py" "$OUTPUT" > "$OUTPUT/analyze-hand.log"
python3 "$OUTPUT/analyze-integration.py" "$OUTPUT" > "$OUTPUT/analyze-integration.log"
echo "summaries: $OUTPUT/hand-dynamics-summary.json $OUTPUT/integration-summary.json"
