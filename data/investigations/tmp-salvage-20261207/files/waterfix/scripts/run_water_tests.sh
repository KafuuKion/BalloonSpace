#!/usr/bin/env bash
# Usage: run_water_tests.sh <label>   (runs in the waterfix worktree)
set -uo pipefail
label="$1"
WT=~/Documents/Dev/BalloonSpace/data/worktrees/waterfix
OUT=$TMPDIR/balloonspace-claude/waterfix/logs
cd "$WT"
export BALLOON_SWIFTPM_SCRATCH_PATH=$TMPDIR/balloonspace-claude/waterfix/tests
export BALLOON_TEST_JOBS=2
scripts/dev/run_release_tests.sh --filter 'WaterPuffReproTests|ProductionReproTests|HydrostaticsTests|LiquidCommandTests|LiquidOutflowTests|WaterGrabTests' > "$OUT/tests-$label.log" 2>&1
echo "exit=$?" >> "$OUT/tests-$label.log"
