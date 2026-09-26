#!/bin/bash
# P3-F registered mutation controls. Run only after the long-test hold is released.
set -euo pipefail
MATH="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$MATH/../.." && pwd)"
REG="$PROTOTYPE/phase3-integration-bfd-2026-09-24/math"
SCRATCH="${MATH_SCRATCH:-/tmp/balloon-p3f-red}"
mkdir -p "$SCRATCH/module-cache"
export VECLIB_MAXIMUM_THREADS=1
for name in "$@"; do
  case "$name" in RS1|RS2|RS3|RS4) ;; *) echo "unknown P3-F control: $name" >&2; exit 2 ;; esac
  dir="$SCRATCH/$name"
  mkdir -p "$dir"
  for file in Kernel.swift P3ContactMath.swift P3GasMediumMath.swift P3RetreatController.swift WorldGas.swift World.swift; do
    cp "$PROTOTYPE/$file" "$dir/$file"
  done
  (cd "$dir" && patch -s -p1 < "$REG/red-$name.diff")
  swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate \
    "$dir/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" "$dir/P3ContactMath.swift" \
    "$dir/P3GasMediumMath.swift" "$dir/P3RetreatController.swift" "$dir/WorldGas.swift" "$dir/World.swift" \
    "$PROTOTYPE/WorldTests.swift" "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$dir/world-tests"
  gate="$(awk -F '\t' -v n="$name" '$1 == n { print $5 }' "$REG/red-registry.tsv")"
  (cd "$PROTOTYPE" && WORLD_TESTS_ONLY="$gate" BALLOON_SPARSE_BACKEND=accelerate "$dir/world-tests") > "$MATH/red-$name.log" 2>&1 || true
  grep -q "^FAIL $gate " "$MATH/red-$name.log" || { tail -3 "$MATH/red-$name.log"; exit 1; }
  echo "$name: $(tail -1 "$MATH/red-$name.log") | named: $gate | ok"
done
