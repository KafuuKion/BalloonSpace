#!/bin/bash
set -euo pipefail

PROTOTYPE="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH="${Q65_SCRATCH:-${TMPDIR:-/tmp}/balloon-q65-iterations}"
mkdir -p "$SCRATCH/module-cache"
swiftc -swift-version 6 -Onone -warnings-as-errors -framework Accelerate \
  "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" \
  "$PROTOTYPE/P3ContactMath.swift" "$PROTOTYPE/P3GasMediumMath.swift" "$PROTOTYPE/P3RetreatController.swift" \
  "$PROTOTYPE/WorldGas.swift" "$PROTOTYPE/World.swift" "$PROTOTYPE/WorldTests.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/world-tests"
cd "$PROTOTYPE"
WORLD_TESTS_ONLY=Q65 BALLOON_SPARSE_BACKEND="${BALLOON_SPARSE_BACKEND:-portable}" VECLIB_MAXIMUM_THREADS=1 "$SCRATCH/world-tests"
