#!/bin/bash
# Perf profile 2026-09-24 (task P-PROF): per-stage CPU of the data-prototype World step on the decision-275 cost scenes.
# Kernel.swift, World.swift and PortableSparseCholesky.swift come from SOURCE_COMMIT (default 829598d) and are copied to
# $TMPDIR; the worktree sources are never edited. Arms:
#   ARM=instr         sources + make-instrumentation.py (timers), compiled with Profiler.swift
#   ARM=base          unchanged sources, compiled with ProfilerStub.swift (reference timing and outputs)
#   ARM=opt-<a>[+<b>] unchanged sources edited by opt/<a>.py (then opt/<b>.py ...), ProfilerStub.swift; opt/<a>.diff shows the edit
#   ARM=instr-opt-<a>[+<b>]  the same edits, then make-instrumentation.py, Profiler.swift
# BACKEND=portable (default) or accelerate; VECLIB_MAXIMUM_THREADS=1 always (Accelerate control single-threaded).
# PROFILE_FINE=1 adds the per-triangle shape/dissipation split (large timer overhead; shares only).
# Usage: [SOURCE_COMMIT=...] [ARM=...] [BACKEND=...] [OUTPUT_NAME=<dir>] run-profile.sh <run> [<run> ...]
#   runs as in multi-asset/run-multi-asset.sh: cost-<n>, drop-<shape>-<state>, rebound-<tau>-<substeps>, push-<shape>, ...
# Output: results/<OUTPUT_NAME or ARM-BACKEND>/profile-<run>.ndjson (per frame: timing, stateHash, recordHash, per-node
# wall ns and calls; node table last), run-<run>.log, load.log (uptime before and after every run). Full frame records
# go to the scratch directory only.
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
HERE="$PROTOTYPE/perf-profile-2026-09-24"
SOURCE_COMMIT="${SOURCE_COMMIT:-829598d}"
ARM="${ARM:-instr}"
BACKEND="${BACKEND:-portable}"
NAME="${OUTPUT_NAME:-$ARM-$BACKEND}"
[ "${PROFILE_FINE:-0}" = 1 ] && [ -z "${OUTPUT_NAME:-}" ] && NAME="$NAME-fine"
OUTPUT="$HERE/results/$NAME"
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-perf-profile/$SOURCE_COMMIT-$ARM"
mkdir -p "$SCRATCH/module-cache" "$SCRATCH/src" "$SCRATCH/full-$NAME" "$OUTPUT"

build_inputs=("$HERE/ProfileMain.swift" "$HERE/Profiler.swift" "$HERE/ProfilerStub.swift" "$HERE/make-instrumentation.py")
diffs=()
case "$ARM" in
  instr|base) ;;
  opt-*|instr-opt-*)
    list="${ARM#instr-}"; list="${list#opt-}"
    IFS='+' read -ra names <<< "$list"
    for n in "${names[@]}"; do diffs+=("$HERE/opt/$n.py"); build_inputs+=("$HERE/opt/$n.py"); done ;;
  *) echo "unknown ARM $ARM"; exit 2 ;;
esac
stale=0
[ -x "$SCRATCH/profile" ] || stale=1
for f in "${build_inputs[@]}"; do [ "$f" -nt "$SCRATCH/profile" ] && stale=1; done
if [ "$stale" = 1 ]; then
  for f in Kernel.swift World.swift PortableSparseCholesky.swift; do
    git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/$f" > "$SCRATCH/src/$f"
  done
  for d in "${diffs[@]+"${diffs[@]}"}"; do python3 "$d" "$SCRATCH/src" > /dev/null; done
  profiler="$HERE/ProfilerStub.swift"
  if [ "$ARM" = instr ] || [ "${ARM#instr-}" != "$ARM" ]; then
    python3 "$HERE/make-instrumentation.py" "$SCRATCH/src" > /dev/null
    profiler="$HERE/Profiler.swift"
  fi
  swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
    "$SCRATCH/src/Kernel.swift" "$SCRATCH/src/World.swift" "$SCRATCH/src/PortableSparseCholesky.swift" \
    "$PROTOTYPE/probe/AssetAdapter.swift" \
    "$PROTOTYPE/probe/Metrics.swift" \
    "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    "$profiler" "$HERE/ProfileMain.swift" \
    -module-cache-path "$SCRATCH/module-cache" \
    -o "$SCRATCH/profile"
fi

export VECLIB_MAXIMUM_THREADS=1
export BALLOON_SPARSE_BACKEND="$BACKEND"
for run in "$@"; do
    args=()
    case "$run" in
        drop-*) task="P-PROF-drop"; rest="${run#drop-}"; state="${rest##*-}"; shape="${rest%-*}"; args=(--mode drop --shape "$shape" --state "$state") ;;
        push-*) task="P-PROF-push"; args=(--mode push --shape "${run#push-}") ;;
        cost-*) task="P-PROF-cost"; args=(--mode cost --count "${run#cost-}") ;;
        rebound-*) task="P-PROF-rebound"; rest="${run#rebound-}"; args=(--mode rebound --tau "${rest%-*}" --substeps "${rest##*-}") ;;
        squeeze) task="P-PROF-squeeze"; args=(--mode squeeze) ;;
        stack) task="P-PROF-stack"; args=(--mode stack) ;;
        *) echo "unknown run $run"; exit 2 ;;
    esac
    echo "$(date '+%Y-%m-%dT%H:%M:%S%z') start $run arm=$ARM backend=$BACKEND commit=$SOURCE_COMMIT fine=${PROFILE_FINE:-0} $(uptime | sed 's/.*load/load/')" >> "$OUTPUT/load.log"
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
