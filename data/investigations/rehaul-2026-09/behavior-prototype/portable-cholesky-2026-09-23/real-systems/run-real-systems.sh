#!/bin/bash
# Decision 273 real-system A/B: builds RealSystemMain from the working tree, captures real GlobalEnergySystems of the
# single-ball drops and the two-round collision and solves each with Accelerate (VECLIB_MAXIMUM_THREADS=1) and the
# portable backend, then times whole World steps with each backend in alternation. About 2 min on an idle machine.
# Usage: run-real-systems.sh [repetitions per system timing, default 15] [step runs per backend, default 3]
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$HERE/../.." && pwd)"
ROOT="$(git -C "$PROTOTYPE" rev-parse --show-toplevel)"
REPETITIONS="${1:-15}"
STEP_RUNS="${2:-3}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-portable-cholesky/real-systems"
rm -rf "$SCRATCH" && mkdir -p "$SCRATCH/module-cache"
swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate -module-cache-path "$SCRATCH/module-cache" \
  "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/World.swift" "$PROTOTYPE/PortableSparseCholesky.swift" \
  "$HERE/RealSystemMain.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  -o "$SCRATCH/real-systems"
COMMON=(--assets "$ROOT/Resources/meshes" --prototype "$PROTOTYPE")
{
  echo "date $(date '+%Y-%m-%d %H:%M:%S %z'), commit $(git -C "$ROOT" rev-parse --short HEAD)$(git -C "$ROOT" diff --quiet HEAD -- "$PROTOTYPE" || echo '+dirty'), load $(uptime | sed 's/.*load averages*: //')"
  "$SCRATCH/real-systems" --mode systems "${COMMON[@]}" --output "$HERE/systems.ndjson" --repetitions "$REPETITIONS"
  mkdir -p "$HERE/steps"
  for run in $(seq 1 "$STEP_RUNS"); do
    for backend in accelerate portable; do
      BALLOON_SPARSE_BACKEND=$backend "$SCRATCH/real-systems" --mode steps "${COMMON[@]}" --output "$HERE/steps/$backend-$run.ndjson"
    done
  done
  echo "load at end $(uptime | sed 's/.*load averages*: //')"
} | tee "$HERE/run.log"
python3 "$HERE/analyze-real-systems.py"
