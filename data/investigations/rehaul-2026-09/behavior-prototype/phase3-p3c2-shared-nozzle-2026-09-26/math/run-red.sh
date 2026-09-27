#!/bin/bash
set -euo pipefail
CONTROL="${1:?usage: run-red.sh RC1|RC4}"
case "$CONTROL" in RC1) GATE=C6 ;; RC4) GATE=C5s ;; *) echo "unknown control: $CONTROL" >&2; exit 2 ;; esac
MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
SCRATCH="${P3C2_SCRATCH:-${TMPDIR:-/private/tmp}/balloon-p3c2-red}/$CONTROL"
mkdir -p "$SCRATCH"
python3 "$MATH/mutate.py" "$PROTOTYPE/World.swift" "$SCRATCH/World.swift" "$CONTROL"
cd "$PROTOTYPE"
swiftc -swift-version 6 -Onone -warnings-as-errors -module-cache-path "$SCRATCH/module-cache" -framework Accelerate \
  Kernel.swift PortableSparseCholesky.swift P3ContactMath.swift P3GasMediumMath.swift P3RetreatController.swift WorldGas.swift \
  "$SCRATCH/World.swift" WorldTests.swift probe/AssetAdapter.swift probe/Metrics.swift \
  candidate-local-inflation/CandidateLocalInflationAdapter.swift candidate-shared-inflation-reference/SharedInflationAdapter.swift \
  -o "$SCRATCH/world-tests"
set +e
WORLD_TESTS_ONLY="$GATE" "$SCRATCH/world-tests" >"$SCRATCH/run.log" 2>&1
status=$?
set -e
cat "$SCRATCH/run.log"
if [ "$status" -eq 0 ] || ! rg -q "^FAIL $GATE " "$SCRATCH/run.log"; then
  echo "$CONTROL did not kill $GATE" >&2
  exit 1
fi
echo "$CONTROL killed $GATE"
