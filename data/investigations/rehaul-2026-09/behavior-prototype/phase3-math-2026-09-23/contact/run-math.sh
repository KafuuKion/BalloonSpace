#!/bin/bash
# Rebuilds the P3-M contact math gates from the working tree, reruns the green gates and every red control, and checks
# that the green run passes all gates and that each red control turns its named gate(s) to FAIL (not just a nonzero exit).
set -euo pipefail

MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3m-contact/math"
mkdir -p "$SCRATCH/module-cache"

build() { # $1 directory holding P3ContactMath.swift and P3ContactMathTests.swift, $2 output binary
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$1/P3ContactMath.swift" "$1/P3ContactMathTests.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$2"
}

# Red control -> gates that must FAIL under it.
REDS="RF1:F2f RF2:F3f RF4:F1 RF6:F4 RF7:F1 RF8:F1 RF9:F1 RF10:F3f RF11:F3f RB1:G5f RB3:G1 RB4:G1 RB5:G1 RB6:G1 RB7:G1 RB8:G1 RG1:G1 RO1:O2 RO2:O5 RO3:O3 RO4:O5 RO5:O5"
red_count=0
for entry in $REDS; do red_count=$((red_count + 1)); done
problems=0

build "$PROTOTYPE" "$SCRATCH/green"
"$SCRATCH/green" > "$MATH/green.log" 2>&1 || true
green_result="$(tail -1 "$MATH/green.log")"
echo "green: $green_result"
if [[ "$green_result" != "RESULT passed=12 failed=0 total=12" ]]; then
  echo "CHECK FAILED: green run is not 12/12"
  problems=$((problems + 1))
fi

for entry in $REDS; do
  fault="${entry%%:*}"
  gates="${entry#*:}"
  rm -rf "$SCRATCH/$fault" && mkdir -p "$SCRATCH/$fault"
  cp "$PROTOTYPE/P3ContactMath.swift" "$PROTOTYPE/P3ContactMathTests.swift" "$SCRATCH/$fault/"
  (cd "$SCRATCH/$fault" && patch -s -p1 < "$MATH/red-$fault.diff")
  if ! build "$SCRATCH/$fault" "$SCRATCH/$fault/tests" > "$MATH/red-$fault.log" 2>&1; then
    echo "$fault: CHECK FAILED (does not build)"
    problems=$((problems + 1))
    continue
  fi
  "$SCRATCH/$fault/tests" > "$MATH/red-$fault.log" 2>&1 || true
  result="$(tail -1 "$MATH/red-$fault.log")"
  # A red log without any FAIL line must reach the per-gate check below, not trip set -e here.
  failing="$({ grep -o '^FAIL [A-Za-z0-9]*' "$MATH/red-$fault.log" || true; } | cut -d' ' -f2 | tr '\n' ' ')"
  status="ok"
  for gate in ${gates//,/ }; do
    if ! grep -q "^FAIL $gate " "$MATH/red-$fault.log"; then
      status="CHECK FAILED (expected $gate to fail)"
      problems=$((problems + 1))
    fi
  done
  if [[ "$result" != RESULT* ]]; then
    status="CHECK FAILED (no RESULT line)"
    problems=$((problems + 1))
  fi
  echo "$fault: $result; failing: ${failing}; expected: $gates; $status"
done

if [[ $problems -ne 0 ]]; then
  echo "run-math: $problems check(s) failed"
  exit 1
fi
echo "run-math: green 12/12 and all $red_count red controls turned their gates red"
