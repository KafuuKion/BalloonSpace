#!/bin/bash
# P3-H retreat (claude/v2-p3h-2026-09-25): the green part of run-math.sh (same compile commands and environment) on the
# working tree's sources, logs written here, one part at a time (each well under 10 minutes). Copied from
# ../../newton-budget-impl-2026-09-25/math-rv/run-green.sh; P3RetreatController.swift is added to the WorldTests build and
# the WorldTests part is split into the build and one run per log. Build directory: MATH_SCRATCH (default
# $TMPDIR/balloon-v2-p3hold/math); two runs must not share it.
# Usage: run-green.sh kernel|build|world|world-portable|world-dh|world-portable-dh|p3m
set -euo pipefail
MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
SCRATCH="${MATH_SCRATCH:-${TMPDIR:-/tmp}/balloon-v2-p3hold/math}"
mkdir -p "$SCRATCH/module-cache"
export VECLIB_MAXIMUM_THREADS=1
cd "$PROTOTYPE"
case "$1" in
  kernel)
    swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
      "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/KernelTests.swift" \
      -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/kernel-tests"
    BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/kernel-tests" > "$MATH/kernel-tests.log" 2>&1 || true
    echo "kernel accelerate: $(tail -1 "$MATH/kernel-tests.log")"
    BALLOON_SPARSE_BACKEND=portable "$SCRATCH/kernel-tests" > "$MATH/kernel-tests-portable.log" 2>&1 || true
    echo "kernel portable: $(tail -1 "$MATH/kernel-tests-portable.log")" ;;
  build)
    swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
      "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/P3ContactMath.swift" "$PROTOTYPE/P3GasMediumMath.swift" \
      "$PROTOTYPE/P3RetreatController.swift" "$PROTOTYPE/WorldGas.swift" "$PROTOTYPE/World.swift" "$PROTOTYPE/WorldTests.swift" \
      "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
      "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
      "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
      -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/world-tests"
    echo "world-tests built" ;;
  world)
    BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/world-tests" > "$MATH/green.log" 2>&1 || true
    echo "world accelerate: $(tail -1 "$MATH/green.log")" ;;
  world-portable)
    BALLOON_SPARSE_BACKEND=portable "$SCRATCH/world-tests" > "$MATH/green-portable.log" 2>&1 || true
    echo "world portable: $(tail -1 "$MATH/green-portable.log")" ;;
  world-dh)
    BALLOON_SPARSE_BACKEND=accelerate SWIFT_DETERMINISTIC_HASHING=1 "$SCRATCH/world-tests" > "$MATH/green-dh.log" 2>&1 || true
    echo "world accelerate deterministic hashing: $(tail -1 "$MATH/green-dh.log")" ;;
  world-portable-dh)
    BALLOON_SPARSE_BACKEND=portable SWIFT_DETERMINISTIC_HASHING=1 "$SCRATCH/world-tests" > "$MATH/green-portable-dh.log" 2>&1 || true
    echo "world portable deterministic hashing: $(tail -1 "$MATH/green-portable-dh.log")" ;;
  p3m)
    swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
      "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/P3ContactMath.swift" "$PROTOTYPE/P3ContactMathTests.swift" \
      -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/p3m-contact-tests"
    "$SCRATCH/p3m-contact-tests" > "$MATH/p3m-contact-green.log" 2>&1 || true
    echo "p3m contact math: $(tail -1 "$MATH/p3m-contact-green.log")" ;;
  *) echo "unknown part $1"; exit 2 ;;
esac
