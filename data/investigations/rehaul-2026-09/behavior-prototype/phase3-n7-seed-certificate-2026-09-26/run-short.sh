#!/bin/bash
set -euo pipefail

PROTOTYPE="$(cd "$(dirname "$0")/.." && pwd)"
SCRATCH="${N7_SCRATCH:-${TMPDIR:-/tmp}/balloon-n7-certificate}"
mkdir -p "$SCRATCH/module-cache"
WORLD_SOURCE="$PROTOTYPE/World.swift"
MODE="${1:-green}"
if [[ "$MODE" == red ]]; then
  WORLD_SOURCE="$SCRATCH/World-red.swift"
  python3 - "$PROTOTYPE/World.swift" "$WORLD_SOURCE" <<'PY'
from pathlib import Path
import sys
source = Path(sys.argv[1]).read_text()
needle = 'record.seedCertificate = seedCertificate'
assert source.count(needle) == 1
Path(sys.argv[2]).write_text(source.replace(needle, '_ = seedCertificate\n            record.seedCertificate = nil', 1))
PY
elif [[ "$MODE" == red-aggregation ]]; then
  WORLD_SOURCE="$SCRATCH/World-red-aggregation.swift"
  python3 - "$PROTOTYPE/World.swift" "$WORLD_SOURCE" <<'PY'
from pathlib import Path
import sys
source = Path(sys.argv[1]).read_text()
needle = 'pairs[index].weight += weight'
assert source.count(needle) == 1
Path(sys.argv[2]).write_text(source.replace(needle, 'pairs[index].weight = max(pairs[index].weight, weight)', 1))
PY
elif [[ "$MODE" != green ]]; then
  echo "usage: $0 [green|red|red-aggregation]" >&2
  exit 2
fi

swiftc -swift-version 6 -Onone -warnings-as-errors -framework Accelerate \
  "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/PortableSparseCholesky.swift" \
  "$PROTOTYPE/P3ContactMath.swift" "$PROTOTYPE/P3GasMediumMath.swift" "$PROTOTYPE/P3RetreatController.swift" \
  "$PROTOTYPE/WorldGas.swift" "$WORLD_SOURCE" "$PROTOTYPE/WorldTests.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/world-tests-$MODE"
cd "$PROTOTYPE"
if [[ "$MODE" == green ]]; then
  WORLD_TESTS_ONLY='N7a N7b N7c W16 W25' BALLOON_SPARSE_BACKEND=portable VECLIB_MAXIMUM_THREADS=1 "$SCRATCH/world-tests-green"
elif [[ "$MODE" == red-aggregation ]]; then
  set +e
  WORLD_TESTS_ONLY=N7c BALLOON_SPARSE_BACKEND=portable VECLIB_MAXIMUM_THREADS=1 "$SCRATCH/world-tests-red-aggregation" > "$SCRATCH/red-aggregation-result.log" 2>&1
  status=$?
  set -e
  cat "$SCRATCH/red-aggregation-result.log"
  if [[ "$status" -eq 0 ]] || ! grep -Fq 'N7c: two rows totalling 0.7 must beat a 0.6 window row' "$SCRATCH/red-aggregation-result.log"; then
    echo 'N7 aggregation red control did not reach the intended assertion' >&2
    exit 1
  fi
else
  set +e
  WORLD_TESTS_ONLY=W16 BALLOON_SPARSE_BACKEND=portable VECLIB_MAXIMUM_THREADS=1 "$SCRATCH/world-tests-red" > "$SCRATCH/red-result.log" 2>&1
  status=$?
  set -e
  cat "$SCRATCH/red-result.log"
  if [[ "$status" -eq 0 ]] || ! grep -Fq 'FAIL W16 atomic seed failure: W16 must carry its seed infeasibility certificate' "$SCRATCH/red-result.log"; then
    echo 'N7 red control did not reach the intended W16 assertion' >&2
    exit 1
  fi
fi
