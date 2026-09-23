#!/bin/bash
# Perf-opt batch 2026-09-24 (task P-OPT): one round of the before/after arms on the 7 scenes, one process at a time.
# The arms alternate per scene (scene i runs the arms rotated by i + ROTATE: base opt diagoff, opt diagoff base, diagoff
# base opt, ...), so that no arm always runs first or last and core placement does not follow the arm order; give each
# round a different ROTATE (0, 1, 2).
# Usage: OPT_COMMIT=<batch commit> [TAG=r1] [ROTATE=0] [BACKENDS="portable accelerate"] [ARMS="base opt diagoff"] bash rerun-perf.sh
# Output: results/<arm>-<backend>-<TAG>/; the summary is compare-perf.py.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
TAG="${TAG:-r1}"
ROTATE="${ROTATE:-0}"
read -r -a SCENES <<< "cost-1 cost-2 cost-3 cost-5 drop-round-normal drop-treble-normal rebound-0.04-2"
read -r -a ARM_LIST <<< "${ARMS:-base opt diagoff}"
echo "P-OPT perf tag=$TAG rotate=$ROTATE opt=$OPT_COMMIT start $(date '+%Y-%m-%dT%H:%M:%S%z') $(uptime)"
for backend in ${BACKENDS:-portable}; do
  for i in "${!SCENES[@]}"; do
    n=${#ARM_LIST[@]}
    for k in $(seq 0 $((n - 1))); do
      arm=${ARM_LIST[$(( (i + ROTATE + k) % n ))]}
      commit="$OPT_COMMIT"; [ "$arm" = base ] && commit=1098087
      SOURCE_COMMIT=$commit ARM=$arm BACKEND=$backend OUTPUT_NAME="$arm-$backend-$TAG" bash "$HERE/run-perf.sh" "${SCENES[$i]}"
    done
  done
done
echo "P-OPT perf tag=$TAG end $(date '+%Y-%m-%dT%H:%M:%S%z') $(uptime)"
