#!/bin/bash
# P3-F short green gates. MATH_SCRATCH gives this run a private build directory.
set -euo pipefail
MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
SCRATCH="${MATH_SCRATCH:-/tmp/balloon-p3f-softness}"
mkdir -p "$SCRATCH/module-cache"
export VECLIB_MAXIMUM_THREADS=1
if [ "${SKIP_BUILD:-0}" != 1 ]; then
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/P3ContactMath.swift" \
    "$PROTOTYPE/P3GasMediumMath.swift" "$PROTOTYPE/P3RetreatController.swift" "$PROTOTYPE/WorldGas.swift" \
    "$PROTOTYPE/World.swift" "$PROTOTYPE/WorldTests.swift" "$PROTOTYPE/probe/AssetAdapter.swift" \
    "$PROTOTYPE/probe/Metrics.swift" "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/world-tests"
fi
cd "$PROTOTYPE"
WORLD_TESTS_ONLY="${WORLD_TESTS_ONLY:-S1 S2 S3a S3b S3c S4 S4b S5 GS1a GS1b GS8 GS9 W1 W6}" \
  BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/world-tests" | tee "$MATH/focused-green.log"
