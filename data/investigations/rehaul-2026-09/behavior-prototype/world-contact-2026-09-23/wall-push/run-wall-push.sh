#!/bin/bash
# D1 one round balloon pushed by a straight wall. Kernel.swift and World.swift come from the fixed code commit.
# Usage: run-wall-push.sh [0.3|1.0 ...]  (default: 0.3 1.0)
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUTPUT="$PROTOTYPE/world-contact-2026-09-23/wall-push"
SOURCE_COMMIT="b0daa7b4234c22bc67f20c1056106550ab2a2e1b"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-world-contact/wall-push"
mkdir -p "$SCRATCH/module-cache"
git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/Kernel.swift" > "$SCRATCH/Kernel.swift"
git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/World.swift" > "$SCRATCH/World.swift"

swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
  "$SCRATCH/Kernel.swift" "$SCRATCH/World.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" \
  "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$OUTPUT/WallPushMain.swift" \
  -module-cache-path "$SCRATCH/module-cache" \
  -o "$SCRATCH/wall-push"

# Single-threaded Accelerate: the threaded sparse factorization is not bitwise reproducible (see ../math/green.log W1).
export VECLIB_MAXIMUM_THREADS=1
SPEEDS=("$@")
if [ ${#SPEEDS[@]} -eq 0 ]; then SPEEDS=(0.3 1.0); fi
for v in "${SPEEDS[@]}"; do
    "$SCRATCH/wall-push" \
      --assets "$ROOT/Resources/meshes" \
      --mass-input "$PROTOTYPE/world-contact-2026-09-23/two-ball/round-normal-asset-values.json" \
      --speed "$v" \
      --output "$OUTPUT/results-$v.ndjson" \
      --failure-output "$OUTPUT/failure-$v.json" \
      --commit "$SOURCE_COMMIT" > "$OUTPUT/run-$v.log"
    tail -1 "$OUTPUT/run-$v.log"
done
