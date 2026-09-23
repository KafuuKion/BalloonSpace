#!/bin/bash
# Perf profile 2026-09-24 (task P-PROF): one-command rerun for an idle machine. Runs the profile arms and the
# optimization arms on the 7 scenes one process at a time, then the summaries. About 15 to 20 min on performance cores (12 compilations).
# Usage: [TAG=idle-<date>] bash rerun-all.sh
# Output: results/<arm>-<backend>-<TAG>/ (profile arms) and results/<arm>-portable-<TAG>/ (optimization arms);
# summaries in profile-summary-<TAG>.json (every results/ directory) and opt-summary-<TAG>.json (rounds <TAG>).
set -euo pipefail
HERE="$(cd "$(dirname "$0")" && pwd)"
TAG="${TAG:-idle-$(date +%Y%m%d-%H%M)}"
R="cost-1 cost-2 cost-3 cost-5 drop-round-normal drop-treble-normal rebound-0.04-2"
echo "P-PROF rerun tag=$TAG start $(date '+%Y-%m-%dT%H:%M:%S%z') $(uptime)"
for backend in portable accelerate; do
  for arm in instr base; do
    ARM=$arm BACKEND=$backend OUTPUT_NAME="$arm-$backend-$TAG" bash "$HERE/run-profile.sh" $R
  done
done
for arm in opt-pattern opt-reuse opt-ccd opt-material opt-diagoff opt-pattern+reuse+ccd opt-pattern+reuse+ccd+material \
           opt-pattern+reuse+ccd+material+diagoff; do
  ARM=$arm BACKEND=portable OUTPUT_NAME="$arm-portable-$TAG" bash "$HERE/run-profile.sh" $R
done
python3 "$HERE/analyze-profile.py" --out "$HERE/profile-summary-$TAG.json" > /dev/null
python3 "$HERE/compare-opt.py" --rounds "$TAG" --reference "base-portable-$TAG" --out "$HERE/opt-summary-$TAG.json"
echo "P-PROF rerun tag=$TAG end $(date '+%Y-%m-%dT%H:%M:%S%z') $(uptime)"
