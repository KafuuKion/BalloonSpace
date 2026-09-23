#!/bin/bash
# P3-0 short dynamics (task P3-0-D5): round normal at zero gravity dragged by a grab target, or filled 0.5 -> 0.8, with the
# zero-order hold and with the ramp input schedule. Kernel.swift and World.swift come from SOURCE_COMMIT (the working
# tree when unset); single-threaded Accelerate. RED=<Rn> applies the red control math/red-<Rn>.diff to World.swift and
# writes results-<run>-<Rn>.ndjson (R60: the design 0.4 difference rule).
# Usage: [SOURCE_COMMIT=<commit>] [RED=<Rn>] run-input-ramp.sh [drag-hold drag-ramp fill-hold fill-ramp]  (default: all four)
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/phase3-p3-0-2026-09-24/short-dynamics"
COMMIT="${SOURCE_COMMIT:-working-tree}"
SUFFIX="${RED:+-$RED}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3-0/short-dynamics-$COMMIT$SUFFIX"
mkdir -p "$SCRATCH/module-cache"
if [ -n "${SOURCE_COMMIT:-}" ]; then
  git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift" > "$SCRATCH/Kernel.swift"
  git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/World.swift" > "$SCRATCH/World.swift"
else
  cp "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/World.swift" "$SCRATCH/"
fi
if [ -n "${RED:-}" ]; then (cd "$SCRATCH" && patch -s -p1 < "$PROTOTYPE/phase3-p3-0-2026-09-24/math/red-$RED.diff"); fi
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel.swift" "$SCRATCH/World.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$OUTPUT/InputRampMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/input-ramp"

export VECLIB_MAXIMUM_THREADS=1
RUNS=("$@")
if [ ${#RUNS[@]} -eq 0 ]; then RUNS=(drag-hold drag-ramp fill-hold fill-ramp); fi
for run in "${RUNS[@]}"; do
    mode="${run%-*}"
    hold=0; if [ "${run#*-}" = hold ]; then hold=1; fi
    "$SCRATCH/input-ramp" \
      --assets "$ROOT/Resources/meshes" \
      --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
      --mode "$mode" --hold "$hold" \
      --output "$OUTPUT/results-$run$SUFFIX.ndjson" \
      --task "P3-0-D5$SUFFIX" --commit "$COMMIT" > "$OUTPUT/run-$run$SUFFIX.log"
    echo "$run$SUFFIX: $(tail -1 "$OUTPUT/run-$run$SUFFIX.log")"
done
