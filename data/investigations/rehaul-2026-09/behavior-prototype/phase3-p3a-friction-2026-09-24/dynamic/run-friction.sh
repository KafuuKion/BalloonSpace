#!/bin/bash
# P3-A dynamic runs with friction (task P3-A-FD). Kernel.swift, World.swift, P3ContactMath.swift and
# PortableSparseCholesky.swift come from the fixed code commit; single-threaded (VECLIB_MAXIMUM_THREADS=1, Accelerate
# backend as in phase 2). Masses from ../../world-contact-phase2-2026-09-23/mass. Each result file starts with a header
# line (task, start time, commit, parameters) and then one line per frame, appended as the run goes.
# Usage: SOURCE_COMMIT=<commit> run-friction.sh <run> [<run> ...]
#   Sliders follow Q13 (mu = 0.25 f/(1-f), slider 100 -> mu_cap = mu(99) = 24.75); "b<ball>w<window>" in a run name sets
#   them, the default is b80w60 (mu 1.0 and 0.375).
#   runs: carry-w0 carry-w60 (FD1)        press-b0 press-b60 press-b80 (FD2)       drop50-w0 drop50-w60 (FD3, 10 s)
#         push (FD4)                       squeeze-b80w60 squeeze-b100w100 squeeze-rf5 (FD5; rf5: ball mu 1e6)
#         squeeze-hold0-b0w0 squeeze-hold0-b80w60 squeeze-hold0-b100w100 squeeze-hold0-rf5 (FD5, release at the end of the
#         0.5 s approach, the phase 2 hold-0 variant)
#         ear-b80w60 ear-b100w100 ear-throw-b80w60 ear-throw-b100w100 (FD6)       stack-rest pyramid-rest wall-rest (FD7)
#         squeeze-b100w100-outer<n> (diagnostic: Newton outer budget n instead of 8)
#         rebound-<tau>-<substeps>[-b0] (default ball friction; -b0 frictionless)  drop10-<shape>-<state> (10 s, 20 mm)
#         drop10f0-<shape>-<state> (the same without friction)
#         rf5b-hold0-rf5 rf5b-hold0-b80w60 (red control RF5b of FD5: squeeze-hold0 built with red-RF5b.diff, friction along
#         the normal in FrictionFrame.pointTarget, at ball mu 1e6 and at the default sliders)
#         ra11-<run> (cost comparison: <run> built with ../math/red-RA11.diff, the slip tolerance of the friction rows
#         left at the displacement tolerance 1e-7 m; task suffix -RA11)
set -euo pipefail

ROOT="$(git -C "$(dirname "$0")" rev-parse --show-toplevel)"
PROTOTYPE="$ROOT/data/investigations/rehaul-2026-09/behavior-prototype"
SOURCE="$PROTOTYPE/phase3-p3a-friction-2026-09-24/dynamic"
SOURCE_COMMIT="${SOURCE_COMMIT:?set SOURCE_COMMIT to the code commit}"
# build <scratch dir> [<fault diff>]: the runner from the commit's sources, patched with the fault diff when given.
build() {
  local scratch="$1"
  mkdir -p "$scratch/module-cache"
  if [ ! -x "$scratch/friction" ] || [ "$SOURCE/FrictionMain.swift" -nt "$scratch/friction" ]; then
    for file in Kernel.swift World.swift P3ContactMath.swift PortableSparseCholesky.swift; do
      git -C "$ROOT" show "$SOURCE_COMMIT:data/investigations/rehaul-2026-09/behavior-prototype/$file" > "$scratch/$file"
    done
    [ -z "${2:-}" ] || (cd "$scratch" && patch -s -p1 < "$2")
    swiftc -swift-version 6 -warnings-as-errors -O -framework Accelerate \
      "$scratch/Kernel.swift" "$scratch/PortableSparseCholesky.swift" "$scratch/P3ContactMath.swift" "$scratch/World.swift" \
      "$PROTOTYPE/probe/AssetAdapter.swift" "$PROTOTYPE/probe/Metrics.swift" \
      "$PROTOTYPE/candidate-local-inflation/CandidateLocalInflationAdapter.swift" \
      "$PROTOTYPE/candidate-shared-inflation-reference/SharedInflationAdapter.swift" \
      "$SOURCE/FrictionMain.swift" \
      -module-cache-path "$scratch/module-cache" -o "$scratch/friction"
  fi
}
SCRATCH="${TMPDIR:-/tmp}/balloon-v2-p3a/friction-$SOURCE_COMMIT"

mu() { awk -v s="$1" 'BEGIN { f = (s > 99 ? 99 : s) / 100.0; printf "%.17g", 0.25 * f / (1.0 - f) }'; }
sliders() {  # "b<ball>w<window>" anywhere in the name, default b80w60
  local ball=80 window=60
  [[ "$1" =~ b([0-9]+) ]] && ball="${BASH_REMATCH[1]}"
  [[ "$1" =~ w([0-9]+) ]] && window="${BASH_REMATCH[1]}"
  echo "--ball-mu $(mu "$ball") --window-mu $(mu "$window")"
}

export VECLIB_MAXIMUM_THREADS=1 BALLOON_SPARSE_BACKEND=accelerate
for run in "$@"; do
    friction=($(sliders "$run"))
    binary="$SCRATCH"
    base="$run"
    case "$run" in
        rf5b-*) binary="$SCRATCH-RF5b"; build "$binary" "$SOURCE/red-RF5b.diff" ;;
        ra11-*) binary="$SCRATCH-RA11"; build "$binary" "$SOURCE/../math/red-RA11.diff"; base="${run#ra11-}" ;;
        *) build "$binary" ;;
    esac
    case "$base" in
        carry-*) task="P3-A-FD1"; args=(--mode carry) ;;
        press-*) task="P3-A-FD2"; args=(--mode press-slide) ;;
        drop50-*) task="P3-A-FD3"; args=(--mode drop --shape round --state normal --height 0.050 --seconds 10) ;;
        push) task="P3-A-FD4"; args=(--mode push) ;;
        squeeze-b100w100-outer*) task="P3-A-FD5-DIAG"; args=(--mode squeeze --outer-budget "${base##*-outer}") ;;
        squeeze-rf5) task="P3-A-RF5"; args=(--mode squeeze); friction=(--ball-mu 1e6 --window-mu "$(mu 60)") ;;
        squeeze-hold0-rf5) task="P3-A-RF5"; args=(--mode squeeze --hold 0); friction=(--ball-mu 1e6 --window-mu "$(mu 60)") ;;
        squeeze-hold0-*) task="P3-A-FD5"; args=(--mode squeeze --hold 0) ;;
        rf5b-hold0-rf5) task="P3-A-RF5b"; args=(--mode squeeze --hold 0); friction=(--ball-mu 1e6 --window-mu "$(mu 60)") ;;
        rf5b-hold0-*) task="P3-A-RF5b"; args=(--mode squeeze --hold 0) ;;
        squeeze-*) task="P3-A-FD5"; args=(--mode squeeze) ;;
        ear-throw-*) task="P3-A-FD6"; args=(--mode ear-throw) ;;
        ear-*) task="P3-A-FD6"; args=(--mode ear) ;;
        stack-rest) task="P3-A-FD7"; args=(--mode stack-rest) ;;
        pyramid-rest) task="P3-A-FD7"; args=(--mode pyramid-rest) ;;
        wall-rest) task="P3-A-FD7"; args=(--mode wall-rest) ;;
        rebound-*)
            task="P3-A-REBOUND"; rest="${base#rebound-}"; rest="${rest%-b0}"
            args=(--mode rebound --tau "${rest%-*}" --substeps "${rest##*-}")
            [[ "$base" == *-b0 ]] && friction=(--ball-mu 0 --window-mu 0) ;;
        drop10f0-*) task="P3-A-DROP10-F0"; rest="${base#drop10f0-}"; args=(--mode drop --shape "${rest%-*}" --state "${rest##*-}" --height 0.020 --seconds 10); friction=(--ball-mu 0 --window-mu 0) ;;
        drop10-*) task="P3-A-DROP10"; rest="${base#drop10-}"; args=(--mode drop --shape "${rest%-*}" --state "${rest##*-}" --height 0.020 --seconds 10) ;;
        *) echo "unknown run $run"; exit 2 ;;
    esac
    [ "$base" = "$run" ] || task="$task-RA11"
    rm -f "$SOURCE/failure-$run.json"
    "$binary/friction" \
      --assets "$ROOT/Resources/meshes" \
      --mass-dir "$PROTOTYPE/world-contact-phase2-2026-09-23/mass" \
      "${args[@]}" "${friction[@]}" \
      --output "$SOURCE/results-$run.ndjson" \
      --failure-output "$SOURCE/failure-$run.json" \
      --task "$task" --commit "$SOURCE_COMMIT" > "$SOURCE/run-$run.log"
    echo "$run: $(tail -1 "$SOURCE/run-$run.log")"
done
