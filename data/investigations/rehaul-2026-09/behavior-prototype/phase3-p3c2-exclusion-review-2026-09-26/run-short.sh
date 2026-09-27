#!/bin/bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$HERE/.." && pwd)"
SCRATCH="${TMPDIR:-/tmp}/p3c2-exclusion-review"
mkdir -p "$SCRATCH/mc" "$HERE/results"
cd "$PROTOTYPE"
swiftc -swift-version 6 -Onone -warnings-as-errors -framework Accelerate -module-cache-path "$SCRATCH/mc" \
  Kernel.swift PortableSparseCholesky.swift P3ContactMath.swift P3GasMediumMath.swift P3RetreatController.swift WorldGas.swift World.swift WorldTests.swift \
  probe/AssetAdapter.swift probe/Metrics.swift candidate-local-inflation/CandidateLocalInflationAdapter.swift \
  candidate-shared-inflation-reference/SharedInflationAdapter.swift -o "$SCRATCH/world-tests"
WORLD_TESTS_ONLY="${WORLD_TESTS_ONLY:-C4 C5s C5d C6 C2K}" "$SCRATCH/world-tests"
