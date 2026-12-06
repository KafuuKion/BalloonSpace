#!/bin/bash
# usage: run_tests.sh <log> <filter> [ENV=...]  (env passed through by caller)
cd ~/Documents/Dev/BalloonSpace/data/worktrees/renderlight
export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
export BALLOON_SWIFTPM_SCRATCH_PATH=$TMPDIR/balloonspace-claude/renderlight/tests
export BALLOON_TEST_JOBS=2
log=$1; shift
filter=$1; shift
scripts/dev/run_release_tests.sh --filter "$filter" > "$log" 2>&1
echo "exit $?" >> "$log"
