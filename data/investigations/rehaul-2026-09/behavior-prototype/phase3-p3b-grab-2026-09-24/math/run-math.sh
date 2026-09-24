#!/bin/bash
# Phase 3 batch P3-B (grab, move and hand-force reading): rebuilds KernelTests and WorldTests from the working tree, runs
# the green gates with both sparse backends (Accelerate single-threaded and portable; WorldTests also with
# SWIFT_DETERMINISTIC_HASHING=1, which fixes the one intentionally unstable W2 legacy line), the P3-M contact math unit gates
# on the working-tree P3ContactMath.swift (12/12 required) and the red controls R1-R110.
# WorldTests now compiles P3ContactMath.swift (HuberAnchor, GrabWeights) with World.swift.
# R1-R91 are the faults of perf-opt-2026-09-24/math regenerated against the current World.swift with the same changed
# lines (R65 re-anchored after the new hand-record line). R92-R105 belong to this batch:
# R92 (design RB1) hand damping on the absolute anchor motion (the damping target without g1 - g0), R93 (RB3) the
# Huber linear segment as the hard truncation 1/2 min(F, k r) r (the P3-M red-RB3.diff of P3ContactMath.swift), R94 (RB4)
# hand targets under the zero-order hold, R95 move weights 1/n instead of m_i/M, R96 hand work without the damping force,
# R97 switched energy of hand events set to 0, R98 damping reading set to 0, R99 pinned grab still in the energy, R100 hand
# dissipation with the wrong sign, R101 hand target taken at the piece start (a consistent first-order scheme too, so G7 cannot see it; G5 sees the one-piece lag v h), R102 committed World keeps D_hand, R103
# anchor sigma 0.3 sqrt(A) without pi, R104 force cap M g without the 2 N floor, R105 D_hand left out of the Newton energy.
# Review fixes: R106 hand work of an event piece with g0 from the committed anchor instead of the anchor the event left,
# R107 move target at the plain particle mean instead of the mass-weighted centroid, R108 grab caps max(2 N, M g / 2), R109
# switch energy k r^2 / 2 without the Huber cap, R110 release replaces the body's velocities by their mass-weighted mean
# (momentum preserving).
# A red diff patches World.swift, Kernel.swift or P3ContactMath.swift; all three are copied into the fault directory. Red
# controls run four at a time; every red log must contain at least one FAIL and R92-R110 must fail their named gates.
# Optional: RED_LIST="R92 R93" runs only those, SKIP_GREEN=1 skips the green runs.
set -euo pipefail

MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3b/math"
mkdir -p "$SCRATCH/module-cache"
export VECLIB_MAXIMUM_THREADS=1

build_world_tests() {
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$1/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$1/P3ContactMath.swift" "$1/World.swift" "$PROTOTYPE/WorldTests.swift" \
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

  # P3-M contact math unit gates (phase3-math-2026-09-23/contact) on the P3ContactMath.swift this build uses.
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$PROTOTYPE/P3ContactMath.swift" "$PROTOTYPE/P3ContactMathTests.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/p3m-contact-tests"
  "$SCRATCH/p3m-contact-tests" > "$MATH/p3m-contact-green.log" 2>&1 || true
  p3m="$(tail -1 "$MATH/p3m-contact-green.log")"
  [ "$p3m" = "RESULT passed=12 failed=0 total=12" ] || p3m="$p3m CHECK FAILED (expected 12/12)"
  echo "p3m contact math: $p3m"
fi

# Named gates every new red control must turn red.
expected() {
  case "$1" in
    R92) echo "G5" ;; R93) echo "G1" ;; R94) echo "G7" ;; R95) echo "G6" ;; R96) echo "G8" ;; R97) echo "G8" ;;
    R98) echo "G2" ;; R99) echo "G9" ;; R100) echo "G8" ;; R101) echo "G5" ;; R102) echo "G8" ;; R103) echo "G1" ;;
    R104) echo "G1" ;; R105) echo "G2" ;; R106) echo "G8" ;; R107) echo "G6" ;; R108) echo "G1" ;; R109) echo "G8" ;;
    R110) echo "G3" ;; *) echo "" ;;
  esac
}

red() {
  local fault="$1"
  rm -rf "$SCRATCH/$fault" && mkdir -p "$SCRATCH/$fault"
  cp "$PROTOTYPE/World.swift" "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/P3ContactMath.swift" "$SCRATCH/$fault/"
  (cd "$SCRATCH/$fault" && patch -s -p1 < "$MATH/red-$fault.diff")
  build_world_tests "$SCRATCH/$fault" "$SCRATCH/$fault/world-tests"
  BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/$fault/world-tests" > "$MATH/red-$fault.log" 2>&1 || true
  local failing
  failing="$({ grep '^FAIL' "$MATH/red-$fault.log" || true; } | cut -d: -f1 | sed 's/^FAIL //' | cut -d' ' -f1 | tr '\n' ' ')"
  local status="ok"
  [ -n "$failing" ] || status="CHECK FAILED (no FAIL)"
  for gate in $(expected "$fault"); do
    grep -q "^FAIL $gate " "$MATH/red-$fault.log" || status="CHECK FAILED (expected $gate to fail)"
  done
  echo "$fault: $(tail -1 "$MATH/red-$fault.log") | $failing| $status"
}
export -f red build_world_tests expected
export MATH PROTOTYPE SCRATCH
if [ -n "${RED_LIST:-}" ]; then
  printf '%s\n' $RED_LIST | xargs -P 4 -I{} bash -c 'red {}'
else
  seq -f 'R%g' 1 110 | xargs -P 4 -I{} bash -c 'red {}'
fi
