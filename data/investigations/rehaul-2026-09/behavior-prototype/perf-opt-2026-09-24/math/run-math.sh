#!/bin/bash
# Perf-opt batch (orchestrator ruling 10): rebuilds KernelTests and WorldTests from the working tree, runs the green gates
# with both sparse backends (Accelerate single-threaded and portable; WorldTests also with SWIFT_DETERMINISTIC_HASHING=1,
# which fixes the one intentionally unstable W2 legacy line) and the red controls R1-R91.
# R1-R74 are the phase 3 P3-0 faults (phase3-p3-0-2026-09-24/math) regenerated against the current World.swift with the
# same changed lines (R65-R68 re-indented inside the new segment-diagnostics switch, same text). R75-R85 belong to this
# batch: R75 cache key without the backend and the drag coupling, R76 cache key with only the row widths (shape), R77 the next outer
# reuses the current outer's system, R78 it reuses the first line-search trial instead of the accepted one, R79 broad-phase
# margin factor 0.5, R80 broad-phase pairs left in sweep order, R81 convergedEnergy off also drops the last correction,
# R82 linearResidual off returns before the low-rank Schur completion, R83 x and y entries of one triangle vertex swapped
# in the material jacobian, R84 the shear strain-rate residual distributed over the sum (same value, other rounding), R85
# the pattern builder reuses the previous row's slots when only the widths match. R86-R91 were added after the review:
# R86 ledger off also skips the acceptance of the solved piece, R87 convergedEnergy off also drops the converged iterate
# from the certified polyline, R88 segmentState off skips the end-state check of the acceptance, R89 one process-global
# pattern cache for every World of capacity 16, R90 broad-phase margin factor 0.999 (below the proven bound 1), R91 the
# broad phase detects non-finite input from its boxes only (min and max hide NaN).
# A red diff patches World.swift or Kernel.swift; both are copied into the fault directory. Red controls run four at a
# time. Optional: RED_LIST="R75 R80" runs only those, SKIP_GREEN=1 skips the green runs.
set -euo pipefail

MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-perf-opt/math"
mkdir -p "$SCRATCH/module-cache"
export VECLIB_MAXIMUM_THREADS=1

build_world_tests() {
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$1/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$1/World.swift" "$PROTOTYPE/WorldTests.swift" \
    "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$2"
}

if [ "${SKIP_GREEN:-0}" != 1 ]; then
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/KernelTests.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/kernel-tests"
  # KernelTests reads fixtures relative to the prototype directory.
  (cd "$PROTOTYPE" && BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/kernel-tests") > "$MATH/kernel-tests.log" 2>&1 || true
  echo "kernel accelerate: $(tail -1 "$MATH/kernel-tests.log")"
  (cd "$PROTOTYPE" && BALLOON_SPARSE_BACKEND=portable "$SCRATCH/kernel-tests") > "$MATH/kernel-tests-portable.log" 2>&1 || true
  echo "kernel portable: $(tail -1 "$MATH/kernel-tests-portable.log")"

  build_world_tests "$PROTOTYPE" "$SCRATCH/world-tests"
  BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/world-tests" > "$MATH/green.log" 2>&1 || true
  echo "world accelerate: $(tail -1 "$MATH/green.log")"
  BALLOON_SPARSE_BACKEND=portable "$SCRATCH/world-tests" > "$MATH/green-portable.log" 2>&1 || true
  echo "world portable: $(tail -1 "$MATH/green-portable.log")"
  BALLOON_SPARSE_BACKEND=accelerate SWIFT_DETERMINISTIC_HASHING=1 "$SCRATCH/world-tests" > "$MATH/green-dh.log" 2>&1 || true
  echo "world accelerate deterministic hashing: $(tail -1 "$MATH/green-dh.log")"
  BALLOON_SPARSE_BACKEND=portable SWIFT_DETERMINISTIC_HASHING=1 "$SCRATCH/world-tests" > "$MATH/green-portable-dh.log" 2>&1 || true
  echo "world portable deterministic hashing: $(tail -1 "$MATH/green-portable-dh.log")"
fi

red() {
  local fault="$1"
  rm -rf "$SCRATCH/$fault" && mkdir -p "$SCRATCH/$fault"
  cp "$PROTOTYPE/World.swift" "$PROTOTYPE/Kernel.swift" "$SCRATCH/$fault/"
  (cd "$SCRATCH/$fault" && patch -s -p1 < "$MATH/red-$fault.diff")
  build_world_tests "$SCRATCH/$fault" "$SCRATCH/$fault/world-tests"
  BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/$fault/world-tests" > "$MATH/red-$fault.log" 2>&1 || true
  echo "$fault: $(tail -1 "$MATH/red-$fault.log") | $(grep '^FAIL' "$MATH/red-$fault.log" | cut -d: -f1 | sed 's/^FAIL //' | cut -d' ' -f1 | tr '\n' ' ')"
}
export -f red build_world_tests
export MATH PROTOTYPE SCRATCH
if [ -n "${RED_LIST:-}" ]; then
  printf '%s\n' $RED_LIST | xargs -P 4 -I{} bash -c 'red {}'
else
  seq -f 'R%g' 1 91 | xargs -P 4 -I{} bash -c 'red {}'
fi
