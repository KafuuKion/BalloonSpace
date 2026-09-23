#!/bin/bash
# Decision 273 phase timing: symbolic analysis, numeric factorization and per right-hand-side solves on the real systems
# of ../real-systems, for Accelerate single-threaded (VECLIB_MAXIMUM_THREADS=1), Accelerate with the default thread
# count (unset) and the portable backend. The three arms run in alternation for ROUNDS rounds; samples are pooled.
# analyze-bench.py writes bench.json and bench.png, adding the per-frame CPU of ../dynamic/dynamic-ab.json.
# Usage: run-bench.sh [samples per phase and system per process, default 31] [rounds, default 3]. About 2 min idle.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$HERE/../.." && pwd)"
ROOT="$(git -C "$PROTOTYPE" rev-parse --show-toplevel)"
REPETITIONS="${1:-31}"
ROUNDS="${2:-3}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-portable-cholesky/bench"
rm -rf "$SCRATCH" && mkdir -p "$SCRATCH/module-cache" "$SCRATCH/samples"
swiftc -swift-version 6 -O -warnings-as-errors -framework Accelerate -module-cache-path "$SCRATCH/module-cache" \
  -D PORTABLE_CHOLESKY_BENCH \
  "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/World.swift" "$PROTOTYPE/PortableSparseCholesky.swift" \
  "$HERE/../real-systems/RealSystemMain.swift" "$HERE/BenchMain.swift" \
  "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
  "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
  "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
  -o "$SCRATCH/bench"
COMMON=(--assets "$ROOT/Resources/meshes" --prototype "$PROTOTYPE" --repetitions "$REPETITIONS")
{
  echo "date $(date '+%Y-%m-%d %H:%M:%S %z'), code $(git -C "$ROOT" rev-parse --short HEAD)$(git -C "$ROOT" diff --quiet HEAD -- "$PROTOTYPE/Kernel.swift" "$PROTOTYPE/World.swift" "$PROTOTYPE/PortableSparseCholesky.swift" || echo '+dirty'), samples $REPETITIONS x rounds $ROUNDS, load $(uptime | sed 's/.*load averages*: //'), cpus $(sysctl -n hw.ncpu) ($(sysctl -n machdep.cpu.brand_string))"
  for round in $(seq 1 "$ROUNDS"); do
    env VECLIB_MAXIMUM_THREADS=1 BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/bench" "${COMMON[@]}" --label accelerate-1 --output "$SCRATCH/samples/accelerate-1-$round.ndjson" | tail -1
    env -u VECLIB_MAXIMUM_THREADS BALLOON_SPARSE_BACKEND=accelerate "$SCRATCH/bench" "${COMMON[@]}" --label accelerate-default --output "$SCRATCH/samples/accelerate-default-$round.ndjson" | tail -1
    env -u VECLIB_MAXIMUM_THREADS BALLOON_SPARSE_BACKEND=portable "$SCRATCH/bench" "${COMMON[@]}" --label portable --output "$SCRATCH/samples/portable-$round.ndjson" | tail -1
  done
  echo "load at end $(uptime | sed 's/.*load averages*: //')"
} | tee "$HERE/run.log"
python3 "$HERE/analyze-bench.py" "$SCRATCH/samples"
