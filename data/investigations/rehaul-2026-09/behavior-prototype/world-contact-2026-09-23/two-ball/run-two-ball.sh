#!/bin/bash
# D2 two round balloons head-on. Kernel.swift and World.swift come from the fixed math commit, not the working tree.
# Usage: run-two-ball.sh [a|b ...]  (default: a b)
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/world-contact-2026-09-23/two-ball"
SOURCE_COMMIT="6039100d74a079f2847b0accf3693417e0dd3979"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-world-contact/two-ball"
mkdir -p "$SCRATCH/module-cache"
git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift" > "$SCRATCH/Kernel.swift"
git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/World.swift" > "$SCRATCH/World.swift"

swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel.swift" "$SCRATCH/World.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$OUTPUT/TwoBallMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/two-ball"

# Single-threaded Accelerate: the threaded sparse factorization is not bitwise reproducible (see ../math/green.log W1).
export VECLIB_MAXIMUM_THREADS=1
VARIANTS=("$@")
if [ ${#VARIANTS[@]} -eq 0 ]; then VARIANTS=(a b); fi
for v in "${VARIANTS[@]}"; do
    "$SCRATCH/two-ball" \
      --assets "$ROOT/Resources/meshes" \
      --mass-input "$OUTPUT/round-normal-asset-values.json" \
      --variant "$v" \
      --output "$OUTPUT/results-$v.ndjson" \
      --failure-output "$OUTPUT/failure-$v.json" \
      --commit "$SOURCE_COMMIT" | tee "$OUTPUT/run-$v.log"
done
