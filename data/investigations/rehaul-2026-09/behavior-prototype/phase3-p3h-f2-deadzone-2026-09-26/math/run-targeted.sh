#!/bin/bash
# F2 targeted HD7/HD8 calibration. Each threshold reuses one absolute-path WorldTests build.
set -euo pipefail
ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
P="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
OUT="$P/phase3-p3h-f2-deadzone-2026-09-26/math"
SCRATCH="${F2_SCRATCH:-${TMPDIR:-/private/tmp}/balloon-v2-p3h-f2-20260926}"
mkdir -p "$SCRATCH/module-cache"
if [ "${SKIP_BUILD:-0}" != 1 ]; then
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$P/Kernel.swift" "$P/PortableSparseCholesky.swift" "$P/P3ContactMath.swift" "$P/P3GasMediumMath.swift" \
    "$P/P3RetreatController.swift" "$P/WorldGas.swift" "$P/World.swift" "$P/WorldTests.swift" \
    "$P/probe/AssetAdapter.swift" "$P/probe/Metrics.swift" \
    "$P/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$P/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/world-tests"
fi
export VECLIB_MAXIMUM_THREADS=1
for speed in "$@"; do
  log="$OUT/deadzone-${speed}-HD7-HD8.log"
  if [ "$speed" = default ]; then
    (cd "$P" && unset WORLD_HOLD_DEADZONE_SPEED && WORLD_TESTS_ONLY="HD7 HD8" BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/world-tests") > "$log" 2>&1 || true
  else
    (cd "$P" && WORLD_HOLD_DEADZONE_SPEED="$speed" WORLD_TESTS_ONLY="HD7 HD8" BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/world-tests") > "$log" 2>&1 || true
  fi
  if [ "$(tail -1 "$log")" = "RESULT passed=2 failed=0 total=2" ]; then
    printf '%s %s\n' "$speed" "$(tail -1 "$log")"
  else
    printf '%s %s\n' "$speed" "$(tail -1 "$log")"
  fi
done
