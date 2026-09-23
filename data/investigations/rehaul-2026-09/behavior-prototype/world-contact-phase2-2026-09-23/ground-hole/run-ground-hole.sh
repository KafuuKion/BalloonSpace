#!/bin/bash
# I2-D5 (round dropped on the ground, plus a full-weight stress variant and a 10 s observation), I2-D6 (straight wall
# pushing a resting round along the ground) and I2-D7 (donut hole edge pushing a disc fixture from inside).
# Kernel.swift and World.swift come from the fixed code commit; single-threaded Accelerate. Masses from ../mass.
# Usage: SOURCE_COMMIT=<commit> run-ground-hole.sh [drop drop-full-weight drop-10s ground-push hole-push ...]
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/world-contact-phase2-2026-09-23/ground-hole"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT to the code commit}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-world-phase2/ground-hole"
mkdir -p "$SCRATCH/module-cache"
git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift" > "$SCRATCH/Kernel.swift"
git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/World.swift" > "$SCRATCH/World.swift"

swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel.swift" "$SCRATCH/World.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$OUTPUT/GroundHoleMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/ground-hole"

export VECLIB_MAXIMUM_THREADS=1
RUNS=("$@")
if [ ${#RUNS[@]} -eq 0 ]; then RUNS=(drop drop-full-weight drop-10s ground-push hole-push); fi
for run in "${RUNS[@]}"; do
    mode="$run"; extra=()
    case "$run" in
        drop|drop-full-weight) task="I2-D5" ;;
        drop-10s) task="I2-D5"; mode="drop"; extra=(--seconds 10) ;;
        ground-push) task="I2-D6" ;;
        hole-push) task="I2-D7" ;;
        *) echo "unknown run $run"; exit 2 ;;
    esac
    "$SCRATCH/ground-hole" \
      --assets "$ROOT/Resources/meshes" \
      --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
      --mode "$mode" ${extra[@]+"${extra[@]}"} \
      --output "$OUTPUT/results-$run.ndjson" \
      --failure-output "$OUTPUT/failure-$run.json" \
      --task "$task" --commit "$SOURCE_COMMIT" > "$OUTPUT/run-$run.log"
    tail -1 "$OUTPUT/run-$run.log"
done
