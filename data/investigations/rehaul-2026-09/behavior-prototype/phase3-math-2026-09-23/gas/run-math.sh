#!/bin/bash
# P3-M gas, medium and retreat side: builds the unchanged 1.x Sources/BalloonCore (plus the read-only Oracle1xShim.swift)
# as a Swift 5 module, builds P3GasMediumTests with Kernel.swift, P3GasMediumMath.swift and P3RetreatController.swift
# (Swift 6, -O, -warnings-as-errors), runs the green gates, then every red control red-*.diff. A red control counts only
# if it builds and at least one gate prints FAIL; the script checks that, not just the exit code.
# The test is built from copies in $SCRATCH/src with the driver's incremental mode (per-file objects, the same -O
# non-whole-module compilation as a clean build): the green build starts from an empty object directory, and each red
# control restores both new files, applies its patch and rebuilds only the files that changed.
set -euo pipefail

GAS="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$GAS/../.." && pwd)"
ROOT="$(git -C "$GAS" rev-parse --show-toplevel)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3m-gas/math"
SRC="$SCRATCH/src"
OBJ="$SCRATCH/obj"
mkdir -p "$SCRATCH/module-cache" "$SCRATCH/bc"
rm -rf "$SRC" "$OBJ"
mkdir -p "$SRC" "$OBJ"

swiftc -swift-version 5 -Onone -parse-as-library -module-name BalloonCore -emit-module \
  -emit-module-path "$SCRATCH/bc/BalloonCore.swiftmodule" -emit-library -static -o "$SCRATCH/bc/libBalloonCore.a" \
  "$ROOT"/Sources/BalloonCore/*.swift "$GAS/Oracle1xShim.swift" \
  -module-cache-path "$SCRATCH/module-cache" > "$SCRATCH/bc/build.log" 2>&1

FILES=(Kernel P3GasMediumMath P3RetreatController P3GasMediumTests)
for f in "${FILES[@]}"; do cp "$PROTOTYPE/$f.swift" "$SRC/"; done
{
  printf '{"": {"swift-dependencies": "%s/master.swiftdeps"}' "$OBJ"
  for f in "${FILES[@]}"; do
    printf ', "%s/%s.swift": {"object": "%s/%s.o", "swift-dependencies": "%s/%s.swiftdeps"}' "$SRC" "$f" "$OBJ" "$f" "$OBJ" "$f"
  done
  printf '}\n'
} > "$SCRATCH/output-file-map.json"

build_tests() {
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate -incremental -module-name P3GasMediumTests \
    -output-file-map "$SCRATCH/output-file-map.json" \
    "$SRC/Kernel.swift" "$SRC/P3GasMediumMath.swift" "$SRC/P3RetreatController.swift" "$SRC/P3GasMediumTests.swift" \
    -I "$SCRATCH/bc" -L "$SCRATCH/bc" -lBalloonCore -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/tests"
}

restore_sources() {
  cp "$PROTOTYPE/P3GasMediumMath.swift" "$PROTOTYPE/P3RetreatController.swift" "$SRC/"
}

build_tests > "$SCRATCH/green-build.log" 2>&1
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
  restore_sources
  (cd "$SRC" && patch -s -p1 < "$diff")
  if ! build_tests > "$SCRATCH/build-$fault.log" 2>&1; then
    echo "$fault: BUILD FAILED (see $SCRATCH/build-$fault.log)"
    status=1
    continue
  fi
  "$SCRATCH/tests" "$ROOT" > "$GAS/red-$fault.log" 2>&1 || true
  red_gates="$(grep '^FAIL ' "$GAS/red-$fault.log" | awk '{print $2}' | tr '\n' ' ')"
  if [ -z "$red_gates" ]; then
    echo "$fault: NOT RED ($(tail -1 "$GAS/red-$fault.log"))"
    status=1
  else
    echo "$fault: $(tail -1 "$GAS/red-$fault.log") red gates: $red_gates"
  fi
done
restore_sources
exit $status
