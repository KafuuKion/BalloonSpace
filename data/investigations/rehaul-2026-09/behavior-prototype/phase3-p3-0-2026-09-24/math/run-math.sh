#!/bin/bash
# Rebuilds KernelTests and WorldTests from the working tree and reruns the green gates and the red controls R1-R74.
# R1-R53 are the phase 2 faults (world-contact-phase2-2026-09-23/math) regenerated against the current World.swift with
# the same changed lines; R54-R60 belong to phase 3 batch P3-0 (R54 = design R-P3-0a dampingRate guard, R55 = R-P3-0b
# zero-order hold, R56 inputs at the piece start, R57 a failed piece advances inputTime, R58 every piece takes the whole
# remaining frame input, R59 input work at x0, R60 the design 0.4 difference rule instead of the derivative at the end);
# R61-R74 were added by the review (R61 gas input without the fill dependence of the material reference, R62 fill
# stencil on the far side, R63 and R64 switched grab energy negated or dropped, R65 no hand work in hold mode, R66 and R68
# grabForces negated or with a shifted target, R67 areaResiduals at x0, R69 and R70 a frame start without a command
# freezes the grab ramp or clears the fill rate, R71 compliance ignored in commandGrab, R72 a dampingRate threshold,
# R73 gas input including the material dissipation, R74 grab events identified by vertex and compliance equality).
# Red controls run four at a time; single-threaded Accelerate as in WorldTests main.
set -euo pipefail

MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3-0/math"
mkdir -p "$SCRATCH/module-cache"
export VECLIB_MAXIMUM_THREADS=1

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

red() {
  local fault="$1"
  rm -rf "$SCRATCH/$fault" && mkdir -p "$SCRATCH/$fault"
  cp "$PROTOTYPE/World.swift" "$SCRATCH/$fault/World.swift"
  (cd "$SCRATCH/$fault" && patch -s -p1 < "$MATH/red-$fault.diff")
  build_world_tests "$SCRATCH/$fault/World.swift" "$SCRATCH/$fault/world-tests"
  "$SCRATCH/$fault/world-tests" > "$MATH/red-$fault.log" 2>&1 || true
  echo "$fault: $(tail -1 "$MATH/red-$fault.log")"
}
export -f red build_world_tests
export MATH PROTOTYPE SCRATCH
seq -f 'R%g' 1 74 | xargs -P 4 -I{} bash -c 'red {}'
