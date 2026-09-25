#!/bin/bash
# newton-budget implementation NB-I2 (copied from ../math/run-green.sh of NB-I1, only the header changes): the green part of ../../phase3-integration-ssf-2026-09-25/math/run-math.sh (same
# compile commands and environment) on the working tree's sources, with the logs written here and the runs one at a time
# (the task runs one heavy process at a time; run-math.sh runs the WorldTests two at a time). Red controls are not run
# here (the orchestrator runs the full red run). Build directory: MATH_SCRATCH (default $TMPDIR/balloon-v2-newton-impl/math).
# Usage: run-green.sh kernel|world-plain|world-dh|p3m
#   kernel:      KernelTests, Accelerate and portable (kernel-tests.log, kernel-tests-portable.log)
#   world-plain: build WorldTests, run Accelerate and portable (green.log, green-portable.log)
#   world-dh:    the same binary with SWIFT_DETERMINISTIC_HASHING=1 (green-dh.log, green-portable-dh.log)
#   p3m:         P3-M contact math unit gates (p3m-contact-green.log, 12/12 expected)
set -euo pipefail
MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
SCRATCH="${MATH_SCRATCH:-${TMPDIR:-/tmp}/balloon-v2-newton-impl/math}"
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
  world-plain)
    swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
      "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/P3ContactMath.swift" "$PROTOTYPE/P3GasMediumMath.swift" "$PROTOTYPE/WorldGas.swift" \
      "$PROTOTYPE/World.swift" "$PROTOTYPE/WorldTests.swift" \
      "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
      "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
      "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
      -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/world-tests"
    BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/world-tests" > "$MATH/green.log" 2>&1 || true
    echo "world accelerate: $(tail -1 "$MATH/green.log")"
    BALLOON_SPARSE_BACKEND=portable "$SCRATCH/world-tests" > "$MATH/green-portable.log" 2>&1 || true
    echo "world portable: $(tail -1 "$MATH/green-portable.log")" ;;
  world-dh)
    BALLOON_SPARSE_BACKEND=accelerate SWIFT_DETERMINISTIC_HASHING=1 "$SCRATCH/world-tests" > "$MATH/green-dh.log" 2>&1 || true
    echo "world accelerate deterministic hashing: $(tail -1 "$MATH/green-dh.log")"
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
