#!/usr/bin/env bash
# run_filter.sh <label> <filter-regex>: targeted release tests in the membranevel worktree (env passes through)
set -uo pipefail
label="$1"; filter="$2"
M=$TMPDIR/balloonspace-claude/membranevel
cd ~/Documents/Dev/BalloonSpace/data/worktrees/membranevel
export BALLOON_SWIFTPM_SCRATCH_PATH=$M/testbuild BALLOON_TEST_JOBS=3 SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
scripts/dev/run_release_tests.sh --filter "$filter" > "$M/logs/$label.log" 2>&1
echo "exit=$?" >> "$M/logs/$label.log"
