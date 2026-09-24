#!/bin/bash
# perf-struct 2026-09-24 (task P-STRUCT): one timing round of the arms the README compares, on the 6 scenes, one process
# at a time; the arm order rotates per scene (scene i starts at arm i + ROTATE) so that core placement and load do not
# follow the arm. Give every round its own TAG and ROTATE (0, 1, 2, 3).
# Arms: base (main 32e8405), nochange-t1 and nochange-t4 (treesolve+par+scatter+tri+layout, 1 and 4 threads), and
# knob-t4 (the same plus arms/outer.py and arms/warmfb.py with KNOB_ENV, default warm start + 1e-6 m + chord 1e-3 m, 4 threads).
# Sources: run-struct.sh compiles SOURCE_COMMIT (default 32e8405) extracted with git archive, never the checkout's working
# tree, so this can run on any checkout that contains this directory (the worktree, or main after merging).
# Usage: TAG=<round> ROTATE=<n> [SOURCE_COMMIT=32e8405] [KNOB_ENV="STRUCT_WARM=1 STRUCT_TOL=1e-6 STRUCT_CHORD=1e-3"] bash rerun-timing.sh
# Output: results/timing-<arm>-<TAG>/ (profile-<scene>.ndjson per frame: thread CPU, wall, instructions, hashes).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
TAG="${TAG:-r1}"
ROTATE="${ROTATE:-0}"
KNOB_ENV="${KNOB_ENV:-STRUCT_WARM=1 STRUCT_TOL=1e-6 STRUCT_CHORD=1e-3}"
read -r -a SCENES <<< "cost-1 cost-2 cost-3 cost-5 rebound-0.04-2 squeeze"
ARMS=(base nochange-t1 nochange-t4 knob-t4)
export SOURCE_COMMIT="${SOURCE_COMMIT:-32e8405}"
echo "P-STRUCT timing tag=$TAG rotate=$ROTATE source=$(git -C "$HERE" rev-parse --short "$SOURCE_COMMIT^{commit}") harness=$(git -C "$HERE" rev-parse --short HEAD) start $(date '+%Y-%m-%dT%H:%M:%S%z') $(uptime)"
for i in "${!SCENES[@]}"; do
  for k in 0 1 2 3; do
    arm=${ARMS[$(( (i + ROTATE + k) % 4 ))]}
    case "$arm" in
      base) env ARM=base OUTPUT_NAME="timing-base-$TAG" bash "$HERE/run-struct.sh" "${SCENES[$i]}" ;;
      nochange-t1) env STRUCT_THREADS=1 ARM=opt-treesolve+par+scatter+tri+layout OUTPUT_NAME="timing-nochange-t1-$TAG" bash "$HERE/run-struct.sh" "${SCENES[$i]}" ;;
      nochange-t4) env STRUCT_THREADS=4 ARM=opt-treesolve+par+scatter+tri+layout OUTPUT_NAME="timing-nochange-t4-$TAG" bash "$HERE/run-struct.sh" "${SCENES[$i]}" ;;
      knob-t4) env $KNOB_ENV STRUCT_THREADS=4 ARM=opt-treesolve+par+scatter+tri+layout+outer+warmfb OUTPUT_NAME="timing-knob-t4-$TAG" bash "$HERE/run-struct.sh" "${SCENES[$i]}" ;;
    esac
  done
done
echo "P-STRUCT timing tag=$TAG end $(date '+%Y-%m-%dT%H:%M:%S%z') $(uptime)"
