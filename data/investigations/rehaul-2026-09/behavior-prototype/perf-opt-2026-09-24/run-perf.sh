#!/bin/bash
# Perf-opt batch 2026-09-24: before/after timing of the data-prototype World step on the 7 perf-profile scenes, with the
# harness ProfileMain.swift (copy of perf-profile-2026-09-24/ProfileMain.swift, see its header) and the no-op profiler
# perf-profile-2026-09-24/ProfilerStub.swift. Kernel.swift, World.swift and PortableSparseCholesky.swift come from a commit
# (git show) into $TMPDIR, so the worktree is never edited. Arms:
#   ARM=base     SOURCE_COMMIT (default 1098087, main before the batch)
#   ARM=opt      SOURCE_COMMIT (the batch commit), built with -D PERF_OPT, every diagnostic on
#   ARM=diagoff  as opt, run with PERF_DIAGNOSTICS=off (ledger, converged energy and linear residual off)
# BACKEND=portable (default) or accelerate; VECLIB_MAXIMUM_THREADS=1 always. OUTPUT_NAME names the result directory.
# Usage: SOURCE_COMMIT=<commit> ARM=<arm> [BACKEND=...] [OUTPUT_NAME=...] run-perf.sh <run> [<run> ...]
#   runs: cost-<n>, drop-<shape>-<state>, rebound-<tau>-<substeps>
# Output: results/<OUTPUT_NAME or ARM-BACKEND>/profile-<run>.ndjson (per frame: thread CPU, instructions, cycles,
# stateHash, recordHash), run-<run>.log, load.log (uptime before and after every run). Full frame records go to the
# scratch directory only.
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
HERE="$PROTOTYPE/perf-opt-2026-09-24"
PROFILE="$PROTOTYPE/perf-profile-2026-09-24"
ARM="${ARM:-base}"
SOURCE_COMMIT="${SOURCE_COMMIT:-1098087}"
BACKEND="${BACKEND:-portable}"
NAME="${OUTPUT_NAME:-$ARM-$BACKEND}"
OUTPUT="$HERE/results/$NAME"
BUILD="${ARM/diagoff/opt}"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-perf-opt/$SOURCE_COMMIT-$BUILD"
mkdir -p "$SCRATCH/module-cache" "$SCRATCH/src" "$SCRATCH/full-$NAME" "$OUTPUT"

flags=()
case "$ARM" in
  base) ;;
  opt|diagoff) flags=(-D PERF_OPT) ;;
  *) echo "unknown ARM $ARM"; exit 2 ;;
esac
if [ ! -x "$SCRATCH/profile" ] || [ "$HERE/ProfileMain.swift" -nt "$SCRATCH/profile" ]; then
  for f in Kernel.swift World.swift PortableSparseCholesky.swift; do
    git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/$f" > "$SCRATCH/src/$f"
  done
  swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate "${flags[@]+"${flags[@]}"}" \
    "$SCRATCH/src/Kernel.swift" "$SCRATCH/src/World.swift" "$SCRATCH/src/PortableSparseCholesky.swift" \
    "$PROTOTYPE/probe/AssetAdapter.swift" \
    "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    "$PROFILE/ProfilerStub.swift" "$HERE/ProfileMain.swift" \
    -module-cache-path "$SCRATCH/module-cache" \
    -o "$SCRATCH/profile"
fi

export VECLIB_MAXIMUM_THREADS=1
export BALLOON_SPARSE_BACKEND="$BACKEND"
if [ "$ARM" = diagoff ]; then export PERF_DIAGNOSTICS=off; else unset PERF_DIAGNOSTICS; fi
for run in "$@"; do
    args=()
    case "$run" in
        drop-*) task="P-OPT-drop"; rest="${run#drop-}"; state="${rest##*-}"; shape="${rest%-*}"; args=(--mode drop --shape "$shape" --state "$state") ;;
        cost-*) task="P-OPT-cost"; args=(--mode cost --count "${run#cost-}") ;;
        rebound-*) task="P-OPT-rebound"; rest="${run#rebound-}"; args=(--mode rebound --tau "${rest%-*}" --substeps "${rest##*-}") ;;
        *) echo "unknown run $run"; exit 2 ;;
    esac
    echo "$(date '+%Y-%m-%dT%H:%M:%S%z') start $run arm=$ARM backend=$BACKEND commit=$SOURCE_COMMIT $(uptime | sed 's/.*load/load/')" >> "$OUTPUT/load.log"
    "$SCRATCH/profile" \
      --assets "$ROOT/Resources/meshes" \
      --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
      "${args[@]}" \
      --output "$SCRATCH/full-$NAME/results-$run.ndjson" \
      --profile-output "$OUTPUT/profile-$run.ndjson" \
      --failure-output "$SCRATCH/full-$NAME/failure-$run.json" \
      --task "$task" --commit "$SOURCE_COMMIT+$ARM" > "$SCRATCH/full-$NAME/run-$run.log"
    tail -1 "$SCRATCH/full-$NAME/run-$run.log" > "$OUTPUT/run-$run.log"
    echo "$(date '+%Y-%m-%dT%H:%M:%S%z') end $run $(uptime | sed 's/.*load/load/')" >> "$OUTPUT/load.log"
    echo "$NAME $run: $(cat "$OUTPUT/run-$run.log")"
done
