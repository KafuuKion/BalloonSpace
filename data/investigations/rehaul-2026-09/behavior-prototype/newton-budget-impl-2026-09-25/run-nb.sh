#!/bin/bash
# newton-budget implementation NB-I1 (2026-09-25; copied from ../newton-budget-2026-09-24/run-nb.sh, only the scratch
# directory, the source commit and the reference runs change): one run of a built arm (build.sh), one process at a time, Accelerate single-threaded
# for the P3-A runs (as P3-A) and portable single-threaded for the P-STRUCT runs (as P-STRUCT), VECLIB_MAXIMUM_THREADS=1.
# Usage: [NB_* knobs] run-nb.sh <arm> <label> <run>
#   P3-A runs (FrictionMain.swift, the arguments of phase3-p3a-friction-2026-09-24/dynamic/run-friction.sh):
#     squeeze-b100w100 squeeze-b80w60 squeeze-hold0-b100w100 rebound-0.04-2 rebound-0.04-2-b0 rebound-0.04-8
#     drop10-<shape>-<state> press-b80 carry-w60 push ear-b100w100 ear-throw-b100w100 stack-rest pyramid-rest wall-rest
#     squeeze-b100w100-outer<n> squeeze-b100w100-s<n> (FD5 100/100 with n substeps per 1/120 s frame)
#   P-STRUCT runs (ProfileMain.swift, PERF_DIAGNOSTICS=on so the ledger is recorded): pstruct-cost-<n>
#     pstruct-rebound-0.04-2 pstruct-squeeze
# Output (scratch, $TMPDIR/balloon-v2-newton-impl/results): <label>/<run>.ndjson (frame records; P-STRUCT: the full record, profile lines to scratch),
#         <label>/<run>.census.ndjson (when NB_CENSUS=1: set to that path), <label>/<run>.log (last line).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
ARM="$1"; LABEL="$2"; RUN="$3"
S="${TMPDIR:-/tmp}/balloon-v2-newton-impl"
B="$S/build-$ARM"
SRC="$S/src-$(cat "$B/source-commit")"
P="$SRC/data/investigations/rehaul-2026-09/behavior-prototype"
OUT="${TMPDIR:-/tmp}/balloon-v2-newton-impl/results/$LABEL"
mkdir -p "$OUT" "$S/scratch/$LABEL"
if [ "${NB_CENSUS:-}" = 1 ]; then export NB_CENSUS="$OUT/$RUN.census.ndjson"; rm -f "$NB_CENSUS"; else unset NB_CENSUS; fi
export VECLIB_MAXIMUM_THREADS=1
mu() { awk -v s="$1" 'BEGIN { f = (s > 99 ? 99 : s) / 100.0; printf "%.17g", 0.25 * f / (1.0 - f) }'; }
sliders() {
  local ball=80 window=60
  [[ "$1" =~ b([0-9]+) ]] && ball="${BASH_REMATCH[1]}"
  [[ "$1" =~ w([0-9]+) ]] && window="${BASH_REMATCH[1]}"
  echo "--ball-mu $(mu "$ball") --window-mu $(mu "$window")"
}
knobs="$( (env | grep '^NB_' | grep -v '^NB_CENSUS' || true) | sort | tr '\n' ' ')"
case "$RUN" in
  pstruct-*)
    export BALLOON_SPARSE_BACKEND=portable PERF_DIAGNOSTICS="${PERF_DIAGNOSTICS:-on}"
    base="${RUN#pstruct-}"
    case "$base" in
      cost-*) args=(--mode cost --count "${base#cost-}") ;;
      rebound-*) rest="${base#rebound-}"; args=(--mode rebound --tau "${rest%-*}" --substeps "${rest##*-}") ;;
      squeeze) args=(--mode squeeze) ;;
      *) echo "unknown run $RUN"; exit 2 ;;
    esac
    "$B/profile" --assets "$SRC/Resources/meshes" --mass-dir "$P/world-contact-phase2-2026-09-23/mass" "${args[@]}" \
      --output "$OUT/$RUN.ndjson" --profile-output "$S/scratch/$LABEL/profile-$RUN.ndjson" \
      --failure-output "$OUT/$RUN.failure.json" --task "NB-$LABEL-$RUN" --commit "$(cat "$B/source-commit")+$ARM $knobs" > "$S/scratch/$LABEL/run-$RUN.log"
    tail -1 "$S/scratch/$LABEL/run-$RUN.log" > "$OUT/$RUN.log" ;;
  *)
    export BALLOON_SPARSE_BACKEND=accelerate
    friction=($(sliders "$RUN"))
    case "$RUN" in
      squeeze-b100w100-outer*) args=(--mode squeeze --outer-budget "${RUN##*-outer}") ;;
      squeeze-b100w100-s[0-9]*) args=(--mode squeeze --substeps "${RUN##*-s}") ;;
      squeeze-hold0-*) args=(--mode squeeze --hold 0) ;;
      squeeze-*) args=(--mode squeeze) ;;
      rebound-*) rest="${RUN#rebound-}"; rest="${rest%-b0}"; args=(--mode rebound --tau "${rest%-*}" --substeps "${rest##*-}")
                 [[ "$RUN" == *-b0 ]] && friction=(--ball-mu 0 --window-mu 0) ;;
      drop10-*) rest="${RUN#drop10-}"; args=(--mode drop --shape "${rest%-*}" --state "${rest##*-}" --height 0.020 --seconds 10) ;;
      press-*) args=(--mode press-slide) ;;
      carry-*) args=(--mode carry) ;;
      push) args=(--mode push) ;;
      ear-throw-*) args=(--mode ear-throw) ;;
      ear-*) args=(--mode ear) ;;
      stack-rest|pyramid-rest|wall-rest) args=(--mode "$RUN") ;;
      *) echo "unknown run $RUN"; exit 2 ;;
    esac
    "$B/friction" --assets "$SRC/Resources/meshes" --mass-dir "$P/world-contact-phase2-2026-09-23/mass" "${args[@]}" "${friction[@]}" \
      --output "$OUT/$RUN.ndjson" --failure-output "$OUT/$RUN.failure.json" \
      --task "NB-$LABEL-$RUN" --commit "$(cat "$B/source-commit")+$ARM $knobs" > "$S/scratch/$LABEL/run-$RUN.log"
    tail -1 "$S/scratch/$LABEL/run-$RUN.log" > "$OUT/$RUN.log" ;;
esac
echo "$LABEL $RUN: $(cat "$OUT/$RUN.log")"
