#!/bin/bash
# SSF-Q67 numerical check at the limit: builds LimitMain.swift against copies of the working-tree sources in
# $TMPDIR/ssf-q67-dyn/<arm> (nothing in the checkout is modified). Arms: base (unchanged copies) and nb (the newton-budget
# arm, newton-budget-2026-09-24/arms/nb.py applied to the copied World.swift: NB_CENSUS writes one JSON line per segment;
# without NB_POLICY the solver is bitwise the base one; NB_POLICY=extend NB_CAP=32 is the recommended cap-32 prototype,
# nb-arm.diff of that directory).
# Usage: build.sh <arm>
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
P="$(cd "$HERE/../.." && pwd)"
ARM="$1"
B="${TMPDIR:-/tmp}/ssf-q67-dyn/$ARM"
rm -rf "$B"; mkdir -p "$B/src" "$B/mc"
for f in Kernel.swift World.swift WorldGas.swift P3ContactMath.swift P3GasMediumMath.swift PortableSparseCholesky.swift; do cp "$P/$f" "$B/src/"; done
case "$ARM" in
  base) ;;
  nb) python3 "$P/newton-budget-2026-09-24/arms/nb.py" "$B/src" ;;
  *) echo "unknown arm $ARM"; exit 2 ;;
esac
(cd "$B/src" && diff -u "$P/World.swift" World.swift || true) > "$B/arm.diff"
swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate -parse-as-library \
  "$B/src/Kernel.swift" "$B/src/PortableSparseCholesky.swift" "$B/src/P3ContactMath.swift" "$B/src/P3GasMediumMath.swift" \
  "$B/src/WorldGas.swift" "$B/src/World.swift" "$P/probe/AssetAdapter.swift" "$P/probe/Metrics.swift" \
  "$P/candidate-local-inflation/CandidateLocalInflationAdapter.swift" "$P/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  "$HERE/LimitMain.swift" -module-cache-path "$B/mc" -o "$B/limit"
echo "built $B/limit"
