#!/bin/bash
# perf-struct 2026-09-24: builds one arm of the data-prototype World from the worktree's Kernel.swift, World.swift,
# PortableSparseCholesky.swift and P3ContactMath.swift (main 32e8405, never edited: copies go to $TMPDIR) and runs the
# harness ProfileMain.swift on the given scenes, one process at a time.
# Arms: ARM=base (unchanged sources, no-op profiler), ARM=instr (arms/instr.py timers and per-outer trace),
#       ARM=opt-<a>[+<b>...] (arms/<a>.py, then <b>.py, ... applied to the copies, no-op profiler),
#       ARM=instr-opt-<a>[+...] (the same, then instr.py).
# BACKEND=portable (default) or accelerate; VECLIB_MAXIMUM_THREADS=1 always; PERF_DIAGNOSTICS=off (default here: ledger,
# converged energy and linear residual off, segmentState on) or on. Other environment variables (STRUCT_*) pass
# through to the harness process. OUTPUT_NAME names the result directory (default <ARM>-<BACKEND>-<diag>).
# Usage: ARM=<arm> [BACKEND=...] [PERF_DIAGNOSTICS=off|on] [OUTPUT_NAME=...] run-struct.sh <run> [<run> ...]
#   runs: cost-<n>, drop-<shape>-<state>, rebound-<tau>-<substeps>, squeeze, stack, push-<shape>
# Output: results/<name>/profile-<run>.ndjson (per frame: thread CPU, instructions, cycles, stateHash, recordHash,
# outer iterations, profiler buckets, trace), run-<run>.log, load.log. Full frame records stay in $TMPDIR.
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$HERE/.." && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
ARM="${ARM:-base}"
BACKEND="${BACKEND:-portable}"
DIAG="${PERF_DIAGNOSTICS:-off}"
NAME="${OUTPUT_NAME:-$ARM-$BACKEND-diag$DIAG}"
OUTPUT="$HERE/results/$NAME"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-perf-struct/arm-$ARM"
mkdir -p "$SCRATCH/module-cache" "$SCRATCH/full-$NAME" "$OUTPUT"

profiler="$HERE/ProfilerStub.swift"
scripts=()
case "$ARM" in
  base) ;;
  instr) profiler="$HERE/Profiler.swift"; scripts=(instr) ;;
  opt-*) IFS=+ read -r -a scripts <<< "${ARM#opt-}" ;;
  instr-opt-*) IFS=+ read -r -a scripts <<< "${ARM#instr-opt-}"; scripts+=(instr); profiler="$HERE/Profiler.swift" ;;
  *) echo "unknown ARM $ARM"; exit 2 ;;
esac
stamp="$SCRATCH/stamp"
newest=$(ls -t "$HERE/ProfileMain.swift" "$profiler" "$HERE"/arms/*.py "$PROTOTYPE"/Kernel.swift "$PROTOTYPE"/World.swift | head -1)
if [ ! -x "$SCRATCH/profile" ] || [ "$newest" -nt "$SCRATCH/profile" ]; then
  rm -rf "$SCRATCH/src"; mkdir -p "$SCRATCH/src"
  for f in Kernel.swift World.swift PortableSparseCholesky.swift P3ContactMath.swift; do cp "$PROTOTYPE/$f" "$SCRATCH/src/$f"; done
  for s in "${scripts[@]+"${scripts[@]}"}"; do (cd "$HERE/arms" && python3 "$s.py" "$SCRATCH/src"); done
  (cd "$SCRATCH/src" && diff -u "$PROTOTYPE/Kernel.swift" Kernel.swift; diff -u "$PROTOTYPE/World.swift" World.swift; diff -u "$PROTOTYPE/PortableSparseCholesky.swift" PortableSparseCholesky.swift) > "$SCRATCH/arm.diff" || true
  swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
    "$SCRATCH/src/Kernel.swift" "$SCRATCH/src/World.swift" "$SCRATCH/src/PortableSparseCholesky.swift" "$SCRATCH/src/P3ContactMath.swift" \
    "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    "$profiler" "$HERE/ProfileMain.swift" \
    -module-cache-path "$SCRATCH/module-cache" -o "$SCRATCH/profile"
fi
cp "$SCRATCH/arm.diff" "$OUTPUT/arm.diff"

export VECLIB_MAXIMUM_THREADS=1
export BALLOON_SPARSE_BACKEND="$BACKEND"
export PERF_DIAGNOSTICS="$DIAG"
commit="$(git -C "$ROOT" rev-parse --short HEAD)"
for run in "$@"; do
    args=()
    case "$run" in
        drop-*) rest="${run#drop-}"; state="${rest##*-}"; shape="${rest%-*}"; args=(--mode drop --shape "$shape" --state "$state") ;;
        cost-*) args=(--mode cost --count "${run#cost-}") ;;
        rebound-*) rest="${run#rebound-}"; args=(--mode rebound --tau "${rest%-*}" --substeps "${rest##*-}") ;;
        squeeze) args=(--mode squeeze) ;;
        stack) args=(--mode stack) ;;
        push-*) args=(--mode push --shape "${run#push-}") ;;
        *) echo "unknown run $run"; exit 2 ;;
    esac
    echo "$(date '+%Y-%m-%dT%H:%M:%S%z') start $run arm=$ARM backend=$BACKEND diag=$DIAG commit=$commit $(env | grep '^STRUCT_' | tr '\n' ' ')$(uptime | sed 's/.*load/load/')" >> "$OUTPUT/load.log"
    "$SCRATCH/profile" \
      --assets "$ROOT/Resources/meshes" \
      --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
      "${args[@]}" \
      --output "$SCRATCH/full-$NAME/results-$run.ndjson" \
      --profile-output "$OUTPUT/profile-$run.ndjson" \
      --failure-output "$SCRATCH/full-$NAME/failure-$run.json" \
      --task "P-STRUCT-$run" --commit "$commit+$ARM" > "$SCRATCH/full-$NAME/run-$run.log"
    tail -1 "$SCRATCH/full-$NAME/run-$run.log" > "$OUTPUT/run-$run.log"
    echo "$(date '+%Y-%m-%dT%H:%M:%S%z') end $run $(uptime | sed 's/.*load/load/')" >> "$OUTPUT/load.log"
    echo "$NAME $run: $(cat "$OUTPUT/run-$run.log")"
done
