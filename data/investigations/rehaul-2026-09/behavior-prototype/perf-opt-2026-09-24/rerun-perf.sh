#!/bin/bash
# Perf-opt batch 2026-09-24 (task P-OPT): one round of the before/after arms on the 7 scenes, one process at a time.
# Usage: OPT_COMMIT=<batch commit> [TAG=r1] [BACKENDS="portable accelerate"] [ARMS="base opt diagoff"] bash rerun-perf.sh
# Output: results/<arm>-<backend>-<TAG>/; the summary is compare-perf.py.
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
TAG="${TAG:-r1}"
R="cost-1 cost-2 cost-3 cost-5 drop-round-normal drop-treble-normal rebound-0.04-2"
echo "P-OPT perf tag=$TAG opt=$OPT_COMMIT start $(date '+%Y-%m-%dT%H:%M:%S%z') $(uptime)"
for backend in ${BACKENDS:-portable}; do
  for arm in ${ARMS:-base opt diagoff}; do
    commit="$OPT_COMMIT"; [ "$arm" = base ] && commit=1098087
    SOURCE_COMMIT=$commit ARM=$arm BACKEND=$backend OUTPUT_NAME="$arm-$backend-$TAG" bash "$HERE/run-perf.sh" $R
  done
done
echo "P-OPT perf tag=$TAG end $(date '+%Y-%m-%dT%H:%M:%S%z') $(uptime)"
