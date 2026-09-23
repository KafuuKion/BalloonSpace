#!/bin/bash
# P3-M gas, medium and retreat side: builds the unchanged 1.x Sources/BalloonCore (plus the read-only Oracle1xShim.swift)
# as a Swift 5 module, builds P3GasMediumTests with Kernel.swift, P3GasMediumMath.swift and P3RetreatController.swift
# (Swift 6, -O, -warnings-as-errors), runs the green gates, then every red control red-*.diff. A red control counts only
# if it builds and at least one gate prints FAIL; the script checks that, not just the exit code.
set -euo pipefail

GAS="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$GAS/../.." && pwd)"
ROOT="$(git -C "$GAS" rev-parse --show-toplevel)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3m-gas/math"
mkdir -p "$SCRATCH/module-cache" "$SCRATCH/bc"

swiftc -swift-version 5 -Onone -parse-as-library -module-name BalloonCore -emit-module \
  -emit-module-path "$SCRATCH/bc/BalloonCore.swiftmodule" -emit-library -static -o "$SCRATCH/bc/libBalloonCore.a" \
  "$ROOT"/Sources/BalloonCore/*.swift "$GAS/Oracle1xShim.swift" \
  -module-cache-path "$SCRATCH/module-cache" > "$SCRATCH/bc/build.log" 2>&1

build_tests() {  # math file, controller file, output
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$PROTOTYPE/Kernel.swift" "$1" "$2" "$PROTOTYPE/P3GasMediumTests.swift" \
    -I "$SCRATCH/bc" -L "$SCRATCH/bc" -lBalloonCore -module-cache-path "$SCRATCH/module-cache" -o "$3"
}

build_tests "$PROTOTYPE/P3GasMediumMath.swift" "$PROTOTYPE/P3RetreatController.swift" "$SCRATCH/tests"
"$SCRATCH/tests" "$ROOT" > "$GAS/green.log" 2>&1 || true
tail -1 "$GAS/green.log"
if ! tail -1 "$GAS/green.log" | grep -q "failed=0 "; then
  echo "green run has failing gates" >&2
  exit 1
fi

status=0
for diff in "$GAS"/red-*.diff; do
  fault="$(basename "$diff" .diff)"
  fault="${fault#red-}"
  dir="$SCRATCH/$fault"
  rm -rf "$dir" && mkdir -p "$dir"
  cp "$PROTOTYPE/P3GasMediumMath.swift" "$PROTOTYPE/P3RetreatController.swift" "$dir/"
  (cd "$dir" && patch -s -p1 < "$diff")
  if ! build_tests "$dir/P3GasMediumMath.swift" "$dir/P3RetreatController.swift" "$dir/tests" > "$dir/build.log" 2>&1; then
    echo "$fault: BUILD FAILED (see $dir/build.log)"
    status=1
    continue
  fi
  "$dir/tests" "$ROOT" > "$GAS/red-$fault.log" 2>&1 || true
  red_gates="$(grep '^FAIL ' "$GAS/red-$fault.log" | awk '{print $2}' | tr '\n' ' ')"
  if [ -z "$red_gates" ]; then
    echo "$fault: NOT RED ($(tail -1 "$GAS/red-$fault.log"))"
    status=1
  else
    echo "$fault: $(tail -1 "$GAS/red-$fault.log") red gates: $red_gates"
  fi
done
exit $status
