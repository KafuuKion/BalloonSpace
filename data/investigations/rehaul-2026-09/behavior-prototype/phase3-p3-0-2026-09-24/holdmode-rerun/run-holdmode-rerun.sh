#!/bin/bash
# P3-0 hold-mode spot check (task P3-0-G4): reruns phase 2 multi-asset dynamics with the current World in the zero-order
# hold (the phase 2 runner source with its WorldConfiguration() replaced by WorldConfiguration(inputHoldMode: true)) and
# compares every value except CPU times, start time, commit and task with the committed phase 2 output.
# Kernel.swift and World.swift come from SOURCE_COMMIT (the working tree when unset); single-threaded Accelerate. The
# rerun ndjson stay in the scratch directory; the comparison is written to compare-holdmode.log.
# Usage: [SOURCE_COMMIT=<commit>] run-holdmode-rerun.sh [squeeze drop-round-normal stack rebound-0.04-2 push-round]
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
PHASE2="$PROTOTYPE/world-contact-phase2-2026-09-23/multi-asset"
OUTPUT="$PROTOTYPE/phase3-p3-0-2026-09-24/holdmode-rerun"
COMMIT="${SOURCE_COMMIT:-working-tree}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3-0/holdmode-rerun-$COMMIT"
mkdir -p "$SCRATCH/module-cache" "$SCRATCH/results"
if [ -n "${SOURCE_COMMIT:-}" ]; then
  git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift" > "$SCRATCH/Kernel.swift"
  git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/World.swift" > "$SCRATCH/World.swift"
else
  cp "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/World.swift" "$SCRATCH/"
fi
sed 's/var configuration = WorldConfiguration()/var configuration = WorldConfiguration(inputHoldMode: true)/' "$PHASE2/MultiAssetMain.swift" > "$SCRATCH/MultiAssetMain.swift"
[ "$(grep -c 'WorldConfiguration(inputHoldMode: true)' "$SCRATCH/MultiAssetMain.swift")" = 1 ]
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel.swift" "$SCRATCH/World.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$SCRATCH/MultiAssetMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/multi-asset"

export VECLIB_MAXIMUM_THREADS=1
RUNS=("$@")
if [ ${#RUNS[@]} -eq 0 ]; then RUNS=(squeeze drop-round-normal stack rebound-0.04-2 push-round); fi
for run in "${RUNS[@]}"; do
    case "$run" in
        squeeze) args=(--mode squeeze) ;;
        drop-*) rest="${run#drop-}"; args=(--mode drop --shape "${rest%-*}" --state "${rest##*-}") ;;
        push-*) args=(--mode push --shape "${run#push-}") ;;
        stack) args=(--mode stack) ;;
        rebound-*) rest="${run#rebound-}"; args=(--mode rebound --tau "${rest%-*}" --substeps "${rest##*-}") ;;
        *) echo "unknown run $run"; exit 2 ;;
    esac
    "$SCRATCH/multi-asset" \
      --assets "$ROOT/Resources/meshes" \
      --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
      "${args[@]}" \
      --output "$SCRATCH/results/results-$run.ndjson" \
      --failure-output "$SCRATCH/results/failure-$run.json" \
      --task "P3-0-G4" --commit "$COMMIT" > "$SCRATCH/results/run-$run.log"
    echo "$run: $(tail -1 "$SCRATCH/results/run-$run.log")"
done
python3 "$OUTPUT/compare-holdmode.py" "$SCRATCH/results" "$COMMIT" "${RUNS[@]}"
