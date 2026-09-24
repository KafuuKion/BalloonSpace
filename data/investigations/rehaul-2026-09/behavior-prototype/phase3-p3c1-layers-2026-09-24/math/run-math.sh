#!/bin/bash
# Phase 3 batch P3-C1 (layer filter, pair states, body-pair deferral and the separation potential, design C-a): rebuilds
# KernelTests and WorldTests from the working tree, runs the green gates with both sparse backends (Accelerate
# single-threaded and portable; WorldTests also with SWIFT_DETERMINISTIC_HASHING=1, which fixes the one intentionally
# unstable W2 legacy line), the P3-M contact math unit gates on the working-tree P3ContactMath.swift (12/12 required) and
# the red controls R1-R135.
# R1-R110 are the faults of phase3-p3b-grab-2026-09-24/math regenerated against the current Kernel.swift and World.swift
# with the same changed lines, except R19 and R40, whose changed lines carry the new CCD filter argument and the body-pair
# admission term of this batch (same faults), and R24 and R94, re-anchored after new context lines. R111-R135 belong to
# this batch:
# R111 (design RC2) a returning body pair is admitted without the strict legality check, R112 (RC3) E_sep left out of the
# Newton energy, R113 (RC5) E_sep as the unsaturated square P A^2/(2 A_c) (changes P3ContactMath.swift), R114 release of an
# excluded body pair not booked, R115 E_sep removal of a deferred pair that is excluded not booked, R116 E_sep switched on at
# excluded -> deferred not booked, R117 CCD owner filter off, R118 end-state check over excluded body pairs, R119 excluded
# pairs merge islands, R120 E_sep Jacobian without the second body, R121 l_ref from the larger body, R122 admission only
# outside the barrier range (E_AB(x0) = 0), R123 windows act on every layer, R124 the ground ignores removal, R125 a layer
# command changes the committed layer at once, R126 body-pair transitions in descending order, R127 unadmitted body pairs in the
# contact energy (excluded pairs never share an island, so the fault is seen through the deferred pairs), R128 deferred pairs do not merge islands, R129 a strictly legal returning pair admitted a piece later,
# R130 a removing body leaves its windows. Added by the review fixes: R131 the CCD owner filter ignores the polyline pairs
# (nil whenever the body pairs are admitted), R132 a removing body keeps its polylines, R133 body-pair strict legality
# without the material containment check, R134 pair transitions after the seed (the seed uses the old pair table), R135
# the ground re-admission books no admission energy.
# A red diff patches World.swift, Kernel.swift or P3ContactMath.swift; all three are copied into the fault directory. Red
# controls run four at a time; every red log must contain at least one FAIL and R92-R135 must fail their named gates.
# Optional: RED_LIST="R111 R112" runs only those, SKIP_GREEN=1 skips the green runs.
set -euo pipefail

MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3c1/math"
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
    R110) echo "G3" ;; R111) echo "C2" ;; R112) echo "C2 C7" ;; R113) echo "C7 C12" ;; R114) echo "C3 C9" ;; R115) echo "C9" ;;
    R116) echo "C2 C9" ;; R117) echo "C1 C8" ;; R118) echo "C1 C8" ;; R119) echo "C1" ;; R120) echo "C7" ;; R121) echo "C7" ;;
    R122) echo "C2" ;; R123) echo "C1" ;; R124) echo "C3 C11" ;; R125) echo "C2 C10" ;; R126) echo "C10" ;; R127) echo "C2 C9" ;;
    R128) echo "C2 C8" ;; R129) echo "C7" ;; R130) echo "C11" ;; R131) echo "C11" ;; R132) echo "C11" ;; R133) echo "C2" ;;
    R134) echo "C2" ;; R135) echo "C11" ;; *) echo "" ;;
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
  seq -f 'R%g' 1 135 | xargs -P 4 -I{} bash -c 'red {}'
fi
