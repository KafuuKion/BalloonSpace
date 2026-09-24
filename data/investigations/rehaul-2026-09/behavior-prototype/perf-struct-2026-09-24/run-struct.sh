#!/bin/bash
# perf-struct 2026-09-24: builds one arm of the data-prototype World and runs the harness ProfileMain.swift on the given
# scenes, one process at a time.
# Source pinning: the compiled sources are never read from the checkout's working tree. Kernel.swift, World.swift,
# PortableSparseCholesky.swift, P3ContactMath.swift, probe/AssetAdapter.swift, probe/Metrics.swift, the two inflation
# adapters, the meshes (Resources/meshes) and the mass files are extracted with `git archive` from SOURCE_COMMIT (default
# 32e8405, the base of every result in this directory) into $TMPDIR/balloon-v2-perf-struct/source-<full commit>/, so the
# same arm measures the same code on any checkout that contains this directory (this worktree, or main after merging),
# whatever later commits did to those files. Only the harness (ProfileMain.swift, the profiler, arms/*.py) comes from the
# checkout this script sits in.
# Build reuse: the binary lives in build-<ARM>-<hash>/, where <hash> covers the arm name, the resolved source commit, the
# content of every extracted source and data file, of the harness files and arms/*.py, and `swiftc --version`; any change
# of any compile input gives a new directory and a fresh build. The hash and the source commit go into load.log and into
# the --commit label (<source>+<ARM>+<hash>); the checkout's HEAD goes into load.log as harness=<commit>.
# Arms: ARM=base (unchanged sources, no-op profiler), ARM=instr (arms/instr.py timers and per-outer trace),
#       ARM=opt-<a>[+<b>...] (arms/<a>.py, then <b>.py, ... applied to the copies, no-op profiler),
#       ARM=instr-opt-<a>[+...] (the same, then instr.py; when the list names instr itself, it runs at that place, so
#       scripts after it can edit the instrumented source, e.g. instr-opt-<a>+instr+clipstat).
# BACKEND=portable (default) or accelerate; VECLIB_MAXIMUM_THREADS=1 always; PERF_DIAGNOSTICS=off (default here: ledger,
# converged energy and linear residual off, segmentState on) or on. Other environment variables (STRUCT_*) pass
# through to the harness process. OUTPUT_NAME names the result directory (default <ARM>-<BACKEND>-<diag>).
# Usage: [SOURCE_COMMIT=<commit>] ARM=<arm> [BACKEND=...] [PERF_DIAGNOSTICS=off|on] [OUTPUT_NAME=...] run-struct.sh <run> [<run> ...]
#   runs: cost-<n>, drop-<shape>-<state>, rebound-<tau>-<substeps>, squeeze, stack, push-<shape>
# Output: results/<name>/profile-<run>.ndjson (per frame: thread CPU, instructions, cycles, stateHash, recordHash,
# outer iterations, profiler buckets, trace), run-<run>.log, load.log. Full frame records stay in
# $TMPDIR/balloon-v2-perf-struct/arm-<ARM>/full-<name>/ (read by dyncompare.py).
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
PROTOTYPE="$(cd "$HERE/.." && pwd)"
ROOT="$(git -C "$HERE" rev-parse --show-toplevel)"
PROTO_REL="$(cd "$PROTOTYPE" && git rev-parse --show-prefix)"
PROTO_REL="${PROTO_REL%/}"
ARM="${ARM:-base}"
BACKEND="${BACKEND:-portable}"
DIAG="${PERF_DIAGNOSTICS:-off}"
NAME="${OUTPUT_NAME:-$ARM-$BACKEND-diag$DIAG}"
OUTPUT="$HERE/results/$NAME"
SOURCE_COMMIT="${SOURCE_COMMIT:-32e8405}"
source_full="$(git -C "$ROOT" rev-parse --verify "$SOURCE_COMMIT^{commit}")"
source_short="${source_full:0:7}"
SCRATCH_ROOT="${TMPDIR:-/tmp}/balloon-v2-perf-struct"
FULL="$SCRATCH_ROOT/arm-$ARM/full-$NAME"
mkdir -p "$FULL" "$OUTPUT"

profiler="$HERE/ProfilerStub.swift"
scripts=()
case "$ARM" in
  base) ;;
  instr) profiler="$HERE/Profiler.swift"; scripts=(instr) ;;
  opt-*) IFS=+ read -r -a scripts <<< "${ARM#opt-}" ;;
  instr-opt-*) IFS=+ read -r -a scripts <<< "${ARM#instr-opt-}"; profiler="$HERE/Profiler.swift"
               [[ " ${scripts[*]} " == *" instr "* ]] || scripts+=(instr) ;;
  *) echo "unknown ARM $ARM"; exit 2 ;;
esac
for s in "${scripts[@]+"${scripts[@]}"}"; do [ -f "$HERE/arms/$s.py" ] || { echo "no arm script arms/$s.py"; exit 2; }; done

# Pristine sources and data of SOURCE_COMMIT (a commit's content never changes, so one extraction per commit).
sources=(Kernel.swift World.swift PortableSparseCholesky.swift P3ContactMath.swift)
adapters=(probe/AssetAdapter.swift probe/Metrics.swift
          candidate-local-inflation/CandidateLocalInflationAdapter.swift
          candidate-shared-inflation-reference/SharedInflationAdapter.swift)
MASS_REL="world-contact-phase2-2026-09-23/mass"
PRISTINE="$SCRATCH_ROOT/source-$source_full"
if [ ! -f "$PRISTINE/.complete" ]; then
  rm -rf "$PRISTINE"; mkdir -p "$PRISTINE"
  paths=(Resources/meshes "$PROTO_REL/$MASS_REL")
  for f in "${sources[@]}" "${adapters[@]}"; do paths+=("$PROTO_REL/$f"); done
  git -C "$ROOT" archive "$source_full" -- "${paths[@]}" | tar -x -C "$PRISTINE"
  touch "$PRISTINE/.complete"
fi
P="$PRISTINE/$PROTO_REL"

build_hash="$(
  {
    echo "arm $ARM"; echo "source $source_full"; swiftc --version 2>&1
    (cd "$PRISTINE" && find . -type f ! -name .complete | LC_ALL=C sort | xargs shasum -a 256)
    (cd "$HERE" && shasum -a 256 ProfileMain.swift "$(basename "$profiler")" arms/*.py)
  } | shasum -a 256 | cut -c1-12
)"
BUILD="$SCRATCH_ROOT/build-$ARM-$build_hash"
if [ ! -x "$BUILD/profile" ]; then
  rm -rf "$BUILD"; mkdir -p "$BUILD/src" "$BUILD/module-cache"
  for f in "${sources[@]}"; do cp "$P/$f" "$BUILD/src/$f"; done
  for s in "${scripts[@]+"${scripts[@]}"}"; do (cd "$HERE/arms" && python3 "$s.py" "$BUILD/src"); done
  (cd "$BUILD/src" && for f in "${sources[@]}"; do diff -u "$P/$f" "$f" || true; done) > "$BUILD/arm.diff"
  swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
    "$BUILD/src/Kernel.swift" "$BUILD/src/World.swift" "$BUILD/src/PortableSparseCholesky.swift" "$BUILD/src/P3ContactMath.swift" \
    "$P/probe/AssetAdapter.swift" "$P/probe/Metrics.swift" \
    "$P/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
    "$P/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
    "$profiler" "$HERE/ProfileMain.swift" \
    -module-cache-path "$BUILD/module-cache" -o "$BUILD/profile.partial"
  mv "$BUILD/profile.partial" "$BUILD/profile"
fi
cp "$BUILD/arm.diff" "$OUTPUT/arm.diff"

export VECLIB_MAXIMUM_THREADS=1
export BALLOON_SPARSE_BACKEND="$BACKEND"
export PERF_DIAGNOSTICS="$DIAG"
harness="$(git -C "$ROOT" rev-parse --short HEAD)"
label="$source_short+$ARM+$build_hash"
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
    echo "$(date '+%Y-%m-%dT%H:%M:%S%z') start $run arm=$ARM backend=$BACKEND diag=$DIAG source=$source_short build=$build_hash harness=$harness $(env | grep '^STRUCT_' | tr '\n' ' ')$(uptime | sed 's/.*load/load/')" >> "$OUTPUT/load.log"
    "$BUILD/profile" \
      --assets "$PRISTINE/Resources/meshes" \
      --mass-dir "$P/$MASS_REL" \
      "${args[@]}" \
      --output "$FULL/results-$run.ndjson" \
      --profile-output "$OUTPUT/profile-$run.ndjson" \
      --failure-output "$FULL/failure-$run.json" \
      --task "P-STRUCT-$run" --commit "$label" > "$FULL/run-$run.log"
    tail -1 "$FULL/run-$run.log" > "$OUTPUT/run-$run.log"
    echo "$(date '+%Y-%m-%dT%H:%M:%S%z') end $run $(uptime | sed 's/.*load/load/')" >> "$OUTPUT/load.log"
    echo "$NAME $run: $(cat "$OUTPUT/run-$run.log")"
done
