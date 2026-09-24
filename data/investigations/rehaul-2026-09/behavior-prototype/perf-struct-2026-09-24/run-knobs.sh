#!/bin/bash
# perf-struct 2026-09-24: the number-changing knobs of arms/outer.py on top of the combined no-change arm, one process at
# a time. PERF_DIAGNOSTICS=off gives the work measure (instructions), on the full records with the energy ledger for
# dyncompare.py. Usage: DIAG=off|on [KNOBS="ref tol6 ..."] [SCENES="..."] [THREADS=1] bash run-knobs.sh
# Result directories: results/knob-<name>-diag<DIAG>[-t<THREADS>].
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
DIAG="${DIAG:-off}"
THREADS="${THREADS:-1}"
SCENES="${SCENES:-cost-1 cost-2 cost-3 cost-5 rebound-0.04-2 squeeze}"
ARM="opt-treesolve+par+scatter+tri+layout+outer"
knob() {
  case "$1" in
    ref) echo "" ;;
    tol6) echo "STRUCT_TOL=1e-6" ;;
    tol5) echo "STRUCT_TOL=1e-5" ;;
    d7) echo "STRUCT_DELTA=1e-7" ;;
    d6) echo "STRUCT_DELTA=1e-6" ;;
    warm) echo "STRUCT_WARM=1" ;;
    chord) echo "STRUCT_CHORD=1e-5" ;;
    chord4) echo "STRUCT_CHORD=1e-4" ;;
    chord3) echo "STRUCT_CHORD=1e-3" ;;
    combo3) echo "STRUCT_WARM=1 STRUCT_TOL=1e-6 STRUCT_CHORD=1e-3" ;;
    tol6c3) echo "STRUCT_TOL=1e-6 STRUCT_CHORD=1e-3" ;;
    wt5c3) echo "STRUCT_WARM=1 STRUCT_TOL=1e-5 STRUCT_CHORD=1e-3" ;;
    acc) echo "STRUCT_TOL=1e-9 STRUCT_BUDGET=24" ;;
    wc3) echo "STRUCT_WARM=1 STRUCT_CHORD=1e-3" ;;
    combo) echo "STRUCT_WARM=1 STRUCT_TOL=1e-6 STRUCT_CHORD=1e-5" ;;
    b4) echo "STRUCT_BUDGET=4" ;;
    b3) echo "STRUCT_BUDGET=3" ;;
    *) echo "unknown knob $1" >&2; exit 2 ;;
  esac
}
suffix=""; [ "$THREADS" != 1 ] && suffix="-t$THREADS"
echo "P-STRUCT knobs diag=$DIAG threads=$THREADS start $(date '+%Y-%m-%dT%H:%M:%S%z') $(uptime)"
for name in ${KNOBS:-ref tol6 tol5 d7 d6 warm chord combo b4 b3}; do
  env $(knob "$name") STRUCT_THREADS="$THREADS" PERF_DIAGNOSTICS="$DIAG" ARM="$ARM" OUTPUT_NAME="knob-$name-diag$DIAG$suffix" \
    bash "$HERE/run-struct.sh" $SCENES
done
echo "P-STRUCT knobs diag=$DIAG end $(date '+%Y-%m-%dT%H:%M:%S%z') $(uptime)"
