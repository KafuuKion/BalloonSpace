#!/usr/bin/env bash
# Usage: run_filter.sh <label> <filter-regex>   targeted release tests in the watersleep worktree (env passes through)
set -uo pipefail
label="$1"; filter="$2"
WT=~/Documents/Dev/BalloonSpace/data/worktrees/watersleep
OUT=$TMPDIR/balloonspace-claude/watersleep/logs
cd "$WT"
export BALLOON_SWIFTPM_SCRATCH_PATH=$TMPDIR/balloonspace-claude/watersleep/testbuild
export BALLOON_TEST_JOBS=3
export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
scripts/dev/run_release_tests.sh --filter "$filter" > "$OUT/$label.log" 2>&1
echo "exit=$?" >> "$OUT/$label.log"
