#!/usr/bin/env bash
# Usage: run_filter.sh <label> <filter-regex> [scratch-name]   targeted release tests in the wetsettle worktree
set -uo pipefail
label="$1"; filter="$2"; scratch="${3:-testbase}"
WT=~/Documents/Dev/BalloonSpace/data/worktrees/wetsettle
OUT=$TMPDIR/balloonspace-claude/wetsettle/logs
cd "$WT"
export BALLOON_SWIFTPM_SCRATCH_PATH=$TMPDIR/balloonspace-claude/wetsettle/$scratch
export BALLOON_TEST_JOBS=2
export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
scripts/dev/run_release_tests.sh --filter "$filter" > "$OUT/$label.log" 2>&1
echo "exit=$?" >> "$OUT/$label.log"
