#!/bin/bash
# Phase 3 batch P3-D1 (single-cell gas bookkeeping): rebuilds KernelTests and WorldTests from the working tree, runs the
# green gates with both sparse backends (Accelerate single-threaded and portable; WorldTests also with
# SWIFT_DETERMINISTIC_HASHING=1, which fixes the one intentionally unstable W2 legacy line), the P3-M contact math unit gates
# on the working-tree P3ContactMath.swift (12/12 required) and the red controls R1-R150.
# WorldTests now also compiles P3GasMediumMath.swift (P3FillMap, P3ChamberResponse) and WorldGas.swift (registration, cell,
# rate channel, piece input) with World.swift.
# R1-R110 are the faults of phase3-p3b-grab-2026-09-24/math regenerated against the current World.swift with the same
# changed lines (R33, R56, R58 and R62 re-anchored on the lines this batch touched). R111-R135 belong to this batch:
# R111 no bypass (every gas body on the mole path), R112 the end fill lags the piece input (Phi(n0)), R113 the zero-order
# hold always (design RD2), R114 accretion keeps the velocities, R115 accretion loss 0, R116 outflow also scales the
# velocities, R117 outflow kinetic 0, R118 weight ratio not rebuilt from n, R119 mole stencil on the far side, R120 the cell
# potential mu dn in the gas input work, R121 gas bodies also in the fill stencil, R122 no 95% removal cap, R123 automatic
# inflation without the standard stop, R124 recovery rate without /0.2, R125 over-inflation truncation off, R126 untie
# without the arm, R127 no auto tie on the ramps, R128 membrane length with the closing chord, R129 nozzle lambda_std not
# re-derived, R130 decision-74 throat thickness left out, R131 occupancy against n_max, R132 ramps ignore the scheduled
# moles, R133 deflation not limited by the scheduled removals, R134 the first input does not leave the bypass, R135 untie
# threshold at 1% of n_max, R136 the fill map without the liquid volume, R137 ramp goals ignore the liquid, R138 no liquid
# mass, R139 automatic and hold inflation stop at n_std despite the liquid, R140 standard gas goal from the current
# ambient (design RD9 for the ambient; softness is P3-F). R141-R150 come from the review fixes: R141 gravity factor from the
# body's constant ratio instead of W(n)/M(n), R142 the mass update applied to the committed World before the trial copy,
# R143 the frozen record keeps n0 as the piece-end moles, R144 toMax refused before the auto tie, R145 no hold cap under
# forbidden over-inflation, R146 no auto tie when an inflate hold begins, R147 the hold cap at n_std despite the liquid (the
# hold half of R139), R148 the masses with the standard air density at any ambient, R149 the recovery suspended while the
# scheduled input is negative, R150 the archive restore from N(0.5) of the current ambient.
# R127 and R136 are re-anchored on the lines the review fixes changed (same faults).
# A red diff patches World.swift, Kernel.swift, P3ContactMath.swift or WorldGas.swift; all are copied into the fault
# directory. Red controls run four at a time; every red log must contain at least one FAIL and R92-R150 must fail their
# named gates (R122 may also stop the process at the positive-moles precondition after GS10 printed its FAIL).
# Optional: RED_LIST="R111 R112" runs only those, SKIP_GREEN=1 skips the green runs.
set -euo pipefail

MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3d1/math"
mkdir -p "$SCRATCH/module-cache"
export VECLIB_MAXIMUM_THREADS=1

build_world_tests() {
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$1/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$1/P3ContactMath.swift" "$1/P3GasMediumMath.swift" "$1/WorldGas.swift" \
    "$1/World.swift" "$PROTOTYPE/WorldTests.swift" \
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
    R110) echo "G3" ;;
    R111) echo "GS1a" ;; R112) echo "GS5" ;; R113) echo "GS5" ;; R114) echo "GS12" ;; R115) echo "GS12" ;; R116) echo "GS12" ;;
    R117) echo "GS12" ;; R118) echo "GS12" ;; R119) echo "GS8" ;; R120) echo "GS8" ;; R121) echo "GS8" ;; R122) echo "GS10" ;;
    R123) echo "GS10" ;; R124) echo "GS10" ;; R125) echo "GS10" ;; R126) echo "GS11" ;; R127) echo "GS11" ;; R128) echo "GS6" ;;
    R129) echo "GS6" ;; R130) echo "GS6" ;; R131) echo "GS9" ;; R132) echo "GS7" ;; R133) echo "GS10" ;; R134) echo "GS7" ;;
    R135) echo "GS11" ;; R136) echo "GS14" ;; R137) echo "GS14" ;; R138) echo "GS14" ;; R139) echo "GS14" ;;
    R140) echo "GS7 GS14" ;; R141) echo "GS15" ;; R142) echo "GS16" ;; R143) echo "GS16" ;; R144) echo "GS11" ;;
    R145) echo "GS10" ;; R146) echo "GS11" ;; R147) echo "GS14" ;; R148) echo "GS7" ;; R149) echo "GS17" ;; R150) echo "GS7" ;;
    *) echo "" ;;
  esac
}

red() {
  local fault="$1"
  rm -rf "$SCRATCH/$fault" && mkdir -p "$SCRATCH/$fault"
  cp "$PROTOTYPE/World.swift" "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/P3ContactMath.swift" "$PROTOTYPE/P3GasMediumMath.swift" "$PROTOTYPE/WorldGas.swift" "$SCRATCH/$fault/"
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
  seq -f 'R%g' 1 150 | xargs -P 4 -I{} bash -c 'red {}'
fi
