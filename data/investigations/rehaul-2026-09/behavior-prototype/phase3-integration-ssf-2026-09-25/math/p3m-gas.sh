#!/bin/bash
# P3-M gas, medium and retreat unit gates (phase3-math-2026-09-23/gas, 37 gates) on the merged P3GasMediumMath.swift and
# Kernel.swift, and their red controls whose diff patches P3GasMediumMath.swift (the file the SSF-Q67 batch changed;
# RG7 was re-anchored by that batch). Adapted from phase3-math-2026-09-23/gas/run-math.sh: the 1.x BalloonCore module
# (Swift 5, -Onone, plus the read-only Oracle1xShim.swift) as there; the tests are built whole-module (-wmo), because the
# merged Kernel.swift needs PortableSparseCholesky.swift, which the incremental file map of the original script lacks
# (the SSF-Q67 batch built the same way). Logs: p3m-gas-green.log and p3m-gas-red-<name>.log in this directory; the
# original logs in phase3-math-2026-09-23/gas are not touched. A red control counts only if it builds and at least one
# gate prints FAIL. Optional: RED_LIST (default every red diff of that directory that patches P3GasMediumMath.swift),
# SKIP_GREEN=1, JOBS (default 4), MATH_SCRATCH (default $TMPDIR/balloon-v2-integ-ssf/p3m-gas).
set -euo pipefail
MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
GAS="$PROTOTYPE/phase3-math-2026-09-23/gas"
ROOT="$(git -C "$MATH" rev-parse --show-toplevel)"
SCRATCH="${MATH_SCRATCH:-${TMPDIR:-/tmp}/balloon-v2-integ-ssf/p3m-gas}"
export VECLIB_MAXIMUM_THREADS=1
mkdir -p "$SCRATCH/module-cache" "$SCRATCH/bc"
if [ ! -f "$SCRATCH/bc/libBalloonCore.a" ] || [ "${SKIP_GREEN:-0}" != 1 ]; then
  swiftc -swift-version 5 -Onone -parse-as-library -module-name BalloonCore -emit-module \
    -emit-module-path "$SCRATCH/bc/BalloonCore.swiftmodule" -emit-library -static -o "$SCRATCH/bc/libBalloonCore.a" \
    "$ROOT"/Sources/BalloonCore/*.swift "$GAS/Oracle1xShim.swift" \
    -module-cache-path "$SCRATCH/module-cache" > "$SCRATCH/bc/build.log" 2>&1
fi

# build <dir with P3GasMediumMath.swift and P3RetreatController.swift> <output>
build() {
  swiftc -swift-version 6 -O -wmo -warnings-as-errors -framework Accelerate -module-name P3GasMediumTests \
    "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$1/P3GasMediumMath.swift" "$1/P3RetreatController.swift" \
    "$PROTOTYPE/P3GasMediumTests.swift" \
    -I "$SCRATCH/bc" -L "$SCRATCH/bc" -lBalloonCore -module-cache-path "$SCRATCH/module-cache" -o "$2"
}

if [ "${SKIP_GREEN:-0}" != 1 ]; then
  build "$PROTOTYPE" "$SCRATCH/tests" > "$SCRATCH/green-build.log" 2>&1
  "$SCRATCH/tests" "$ROOT" > "$MATH/p3m-gas-green.log" 2>&1 || true
  echo "p3m gas green: $(tail -1 "$MATH/p3m-gas-green.log")"
fi

red() {
  local fault="$1" dir="$SCRATCH/red-$1"
  rm -rf "$dir" && mkdir -p "$dir"
  cp "$PROTOTYPE/P3GasMediumMath.swift" "$PROTOTYPE/P3RetreatController.swift" "$dir/"
  (cd "$dir" && patch -s -p1 < "$GAS/red-$fault.diff")
  local log="$MATH/p3m-gas-red-$fault.log"
  if ! build "$dir" "$dir/tests" > "$dir/build.log" 2>&1; then
    cp "$dir/build.log" "$log"; echo "$fault: BUILD FAILED"; return
  fi
  "$dir/tests" "$ROOT" > "$log" 2>&1 || true
  local gates
  gates="$({ grep '^FAIL ' "$log" || true; } | awk '{print $2}' | tr '\n' ' ')"
  if [ -z "$gates" ]; then echo "$fault: NOT RED ($(tail -1 "$log"))"; else echo "$fault: $(tail -1 "$log") red gates: $gates"; fi
}
export -f red build
export MATH PROTOTYPE GAS ROOT SCRATCH
if [ -n "${RED_LIST:-}" ]; then
  list="$RED_LIST"
else
  list="$(grep -l '^+++ b/P3GasMediumMath.swift' "$GAS"/red-*.diff | xargs -n1 basename | sed 's/^red-//; s/\.diff$//' | sort -V)"
fi
printf '%s\n' $list | xargs -P "${JOBS:-4}" -I{} bash -c 'red {}'
