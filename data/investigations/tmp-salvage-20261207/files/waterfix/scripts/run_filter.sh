#!/usr/bin/env bash
# Usage: run_filter.sh <label> <filter-regex> [scratch-name]   targeted release tests in the waterfix worktree
set -uo pipefail
label="$1"; filter="$2"; scratch="${3:-tests2}"
WT=~/Documents/Dev/BalloonSpace/data/worktrees/waterfix
OUT=$TMPDIR/balloonspace-claude/waterfix/logs
cd "$WT"
export BALLOON_SWIFTPM_SCRATCH_PATH=$TMPDIR/balloonspace-claude/waterfix/$scratch
export BALLOON_TEST_JOBS=2
scripts/dev/run_release_tests.sh --filter "$filter" > "$OUT/$label.log" 2>&1
echo "exit=$?" >> "$OUT/$label.log"
