#!/bin/bash
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
P="$(cd "$HERE/../.." && pwd)"
S="${MATH_SCRATCH:-${TMPDIR:-/tmp}/balloon-v2-p3d3-short}"
mkdir -p "$S/module-cache"
swiftc -swift-version 6 -Onone -warnings-as-errors -framework Accelerate -module-cache-path "$S/module-cache" \
  "$P/Kernel.swift" "$P/PortableSparseCholesky.swift" "$P/P3ContactMath.swift" "$P/P3GasMediumMath.swift" \
  "$P/P3RetreatController.swift" "$P/WorldGas.swift" "$P/World.swift" "$P/WorldTests.swift" \
  "$P/probe/AssetAdapter.swift" "$P/probe/Metrics.swift" \
  "$P/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$P/candidate-shared-inflation-reference/SharedInflationAdapter.swift" -o "$S/world-tests"
WORLD_TESTS_ONLY="${WORLD_TESTS_ONLY:-GSD4s GSD4bs GSD5s GS1a GS6 W1 W50 GS13 W66}" VECLIB_MAXIMUM_THREADS=1 "$S/world-tests" | tee "${MATH_LOG:-$HERE/short-gates.log}"
