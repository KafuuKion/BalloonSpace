#!/bin/bash
# I1-D3 (window corner into the side of a round) and I1-D4 (window right edge widening against a round).
# Kernel.swift and World.swift come from the fixed code commit; single-threaded Accelerate.
# Usage: run-window-push.sh [corner-0 corner-0.002 resize-0.002 ...]  (default: all three)
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/world-contact-phase2-2026-09-23/window-push"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT to the code commit}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-world-phase2/window-push"
mkdir -p "$SCRATCH/module-cache"
git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift" > "$SCRATCH/Kernel.swift"
git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/World.swift" > "$SCRATCH/World.swift"

swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel.swift" "$SCRATCH/World.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$OUTPUT/WindowPushMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/window-push"

export VECLIB_MAXIMUM_THREADS=1
RUNS=("$@")
if [ ${#RUNS[@]} -eq 0 ]; then RUNS=(corner-0 corner-0.002 resize-0.002); fi
for run in "${RUNS[@]}"; do
    mode="${run%%-*}"
    radius="${run#*-}"
    task="I1-D3"; if [ "$mode" = resize ]; then task="I1-D4"; fi
    "$SCRATCH/window-push" \
      --assets "$ROOT/Resources/meshes" \
      --mass-input "$PROTOTYPE/world-contact-2026-09-23/two-ball/round-normal-asset-values.json" \
      --mode "$mode" --radius "$radius" \
      --output "$OUTPUT/results-$run.ndjson" \
      --failure-output "$OUTPUT/failure-$run.json" \
      --task "$task" --commit "$SOURCE_COMMIT" > "$OUTPUT/run-$run.log"
    tail -1 "$OUTPUT/run-$run.log"
done
