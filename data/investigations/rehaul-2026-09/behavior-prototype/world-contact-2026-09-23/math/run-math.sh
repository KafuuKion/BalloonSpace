#!/bin/bash
# Rebuilds KernelTests and WorldTests from the working tree and reruns the green gates and the red controls R1-R25.
set -euo pipefail

MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-world-contact/math"
mkdir -p "$SCRATCH/module-cache"

build_world_tests() {
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$1" "$PROTOTYPE/WorldTests.swift" \
    "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$2"
}

swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
  "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/KernelTests.swift" \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/kernel-tests"
# KernelTests reads fixtures relative to the prototype directory.
(cd "$PROTOTYPE" && "$SCRATCH/kernel-tests") > "$MATH/kernel-tests.log" 2>&1 || true
tail -1 "$MATH/kernel-tests.log"

build_world_tests "$PROTOTYPE/World.swift" "$SCRATCH/world-tests"
"$SCRATCH/world-tests" > "$MATH/green.log" 2>&1 || true
tail -1 "$MATH/green.log"

for fault in $(seq -f 'R%g' 1 25); do
  rm -rf "$SCRATCH/$fault" && mkdir -p "$SCRATCH/$fault"
  cp "$PROTOTYPE/World.swift" "$SCRATCH/$fault/World.swift"
  (cd "$SCRATCH/$fault" && patch -s -p1 < "$MATH/red-$fault.diff")
  build_world_tests "$SCRATCH/$fault/World.swift" "$SCRATCH/$fault/world-tests"
  "$SCRATCH/$fault/world-tests" > "$MATH/red-$fault.log" 2>&1 || true
  echo "$fault: $(tail -1 "$MATH/red-$fault.log")"
done
