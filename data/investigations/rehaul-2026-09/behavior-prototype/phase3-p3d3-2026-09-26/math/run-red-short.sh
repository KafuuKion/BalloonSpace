#!/bin/bash
set -euo pipefail
ID="$1"
HERE="$(cd "$(dirname "$0")" && pwd)"
P="$(cd "$HERE/../.." && pwd)"
S="${MATH_SCRATCH:-${TMPDIR:-/tmp}/balloon-v2-p3d3-red-$ID}"
mkdir -p "$S/module-cache"
case "$ID" in
  RD41|RD42|RD44|RD45) FILE=WorldGas.swift ;;
  RD43|RD46|RD47|RD48) FILE=World.swift ;;
  *) echo "unknown red control: $ID" >&2; exit 2 ;;
esac
case "$ID" in
  RD43|RD45) GATE=GSD5s ;;
  RD47) GATE=GSD5ms ;;
  RD48) GATE=GSD5ls ;;
  *) GATE=GSD4s ;;
esac
cp "$P/$FILE" "$S/$FILE"
(cd "$S" && patch --fuzz=0 -p1 < "$HERE/red-$ID.diff")
GAS="$P/WorldGas.swift"
WORLD="$P/World.swift"
if [ "$FILE" = WorldGas.swift ]; then GAS="$S/WorldGas.swift"; else WORLD="$S/World.swift"; fi
swiftc -swift-version 6 -Onone -warnings-as-errors -framework Accelerate -module-cache-path "$S/module-cache" \
  "$P/Kernel.swift" "$P/PortableSparseCholesky.swift" "$P/P3ContactMath.swift" "$P/P3GasMediumMath.swift" \
  "$P/P3RetreatController.swift" "$GAS" "$WORLD" "$P/WorldTests.swift" \
  "$P/probe/AssetAdapter.swift" "$P/probe/Metrics.swift" \
  "$P/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$P/candidate-shared-inflation-reference/SharedInflationAdapter.swift" -o "$S/world-tests"
set +e
WORLD_TESTS_ONLY="$GATE" VECLIB_MAXIMUM_THREADS=1 "$S/world-tests" > "$HERE/red-$ID.log" 2>&1
STATUS=$?
set -e
cat "$HERE/red-$ID.log"
if [ "$STATUS" -eq 0 ] || ! grep -q "^FAIL $GATE " "$HERE/red-$ID.log"; then exit 1; fi
