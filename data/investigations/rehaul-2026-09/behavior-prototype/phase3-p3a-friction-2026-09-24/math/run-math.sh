#!/bin/bash
# P3-A friction batch: rebuilds KernelTests and WorldTests from the working tree, runs the green gates with both sparse
# backends (Accelerate single-threaded and portable; WorldTests also with SWIFT_DETERMINISTIC_HASHING=1, which fixes the
# one intentionally unstable W2 legacy line) and the red controls.
# Since this batch World.swift uses P3ContactMath.swift (FrictionRow), so every World build compiles it too.
# R1-R91 are the perf-opt faults (perf-opt-2026-09-24/math) regenerated against the current World.swift with the same
# changed lines (R65 by hand: its context gained the two friction diagnostic lines). Friction faults of this batch:
# RF1 slip from the source point only (absolute tangential displacement), RF2 f1 with the opposite sign
# (P3ContactMath.swift), RF3 window and polyline target displacement taken as 0 (frame start positions of external nodes
# at W1), RF4 f1' without its 2/eps term (P3ContactMath.swift), RF6 the W54 creep expectation replaced by the linear
# approximation v_eps F/(2 mu lambda) (WorldTests.swift), RA7 deferred body-external pairs build friction frames, RA8 the
# ground uses the balloon coefficient, RA9 frames left in construction order, RA10 body-body kappa w/h instead of w/(2h),
# RA11 the slip-correction tolerance of the friction rows left at the displacement tolerance 1e-7 m, RA12 frictionDissipation booked at x0, RA13 the
# slip-state prediction of the Newton direction switched off (exact direction only). Review fixes: RA14 frictionInputWork
# booked as 0, RA15 n and t of the frames taken from frames rebuilt at the seed z (lambda kept at x0), RA16 only the A -> B
# direction of body pairs (b > a), RA17 the arithmetic instead of the harmonic pair modulus in the cross kappa, RA18 no
# frames when either coefficient is 0, RA19 the default creep speed in the friction rows instead of the configured one,
# RA20 one slip-state prediction pass, RA21 the rounding-floor convergence removed.
# A red diff patches World.swift, Kernel.swift, P3ContactMath.swift or WorldTests.swift; the first three are copied into
# the fault directory. WorldTests.swift finds its fixtures from its own path (#filePath), so a patched copy is placed in a
# mirrored tree (fault/data/investigations/rehaul-2026-09/behavior-prototype with the fixture folders and Resources
# linked). Red controls run four at a time. Optional: RED_LIST="RF1 RA7" runs only those, SKIP_GREEN=1 skips the green
# runs.
set -euo pipefail

MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
ROOT="$(cd "$PROTOTYPE/../../../.." && pwd)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3a/math"
mkdir -p "$SCRATCH/module-cache"
export VECLIB_MAXIMUM_THREADS=1

# build_world_tests <dir with Kernel.swift, P3ContactMath.swift, World.swift> <WorldTests.swift> <output>
build_world_tests() {
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$1/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$1/P3ContactMath.swift" "$1/World.swift" "$2" \
    "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$3"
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

  build_world_tests "$PROTOTYPE" "$PROTOTYPE/WorldTests.swift" "$SCRATCH/world-tests"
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
  local dir="$SCRATCH/$fault"
  rm -rf "$dir" && mkdir -p "$dir"
  cp "$PROTOTYPE/World.swift" "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/P3ContactMath.swift" "$dir/"
  local tests="$PROTOTYPE/WorldTests.swift"
  if grep -q '^+++ b/WorldTests.swift' "$MATH/red-$fault.diff"; then
    local mirror="$dir/data/investigations/rehaul-2026-09/behavior-prototype"
    mkdir -p "$mirror"
    ln -s "$ROOT/Resources" "$dir/Resources"
    ln -s "$PROTOTYPE/physics-1x-mass-drag-audit" "$mirror/physics-1x-mass-drag-audit"
    ln -s "$PROTOTYPE/world-contact-phase2-2026-09-23" "$mirror/world-contact-phase2-2026-09-23"
    cp "$PROTOTYPE/WorldTests.swift" "$dir/WorldTests.swift"
    tests="$mirror/WorldTests.swift"
  fi
  (cd "$dir" && patch -s -p1 < "$MATH/red-$fault.diff")
  [ "$tests" = "$PROTOTYPE/WorldTests.swift" ] || mv "$dir/WorldTests.swift" "$tests"
  build_world_tests "$dir" "$tests" "$dir/world-tests"
  BALLOON_SPARSE_BACKEND=accelerate "$dir/world-tests" > "$MATH/red-$fault.log" 2>&1 || true
  echo "$fault: $(tail -1 "$MATH/red-$fault.log") | $(grep '^FAIL' "$MATH/red-$fault.log" | cut -d: -f1 | sed 's/^FAIL //' | cut -d' ' -f1 | tr '\n' ' ')"
}
export -f red build_world_tests
export MATH PROTOTYPE ROOT SCRATCH
if [ -n "${RED_LIST:-}" ]; then
  printf '%s\n' $RED_LIST | xargs -P 4 -I{} bash -c 'red {}'
else
  { seq -f 'R%g' 1 91; printf '%s\n' RF1 RF2 RF3 RF4 RF6 RA7 RA8 RA9 RA10 RA11 RA12 RA13 RA14 RA15 RA16 RA17 RA18 RA19 RA20 RA21; } | xargs -P 4 -I{} bash -c 'red {}'
fi
