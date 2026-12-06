#!/bin/bash
# Run release tests in the restorefreeze worktree with its own scratch, -j 2.
set -uo pipefail
WT=~/Documents/Dev/BalloonSpace/data/worktrees/restorefreeze
OUT="$TMPDIR/balloonspace-claude/restorefreeze"
export SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk
export BALLOON_SWIFTPM_SCRATCH_PATH="$OUT/tests"
export BALLOON_TEST_JOBS=2
LOG="$OUT/${LOGNAME_OVERRIDE:-test}.log"
start=$(date +%s)
"$WT/scripts/dev/run_release_tests.sh" "$@" > "$LOG" 2>&1
code=$?
echo "exit=$code seconds=$(( $(date +%s) - start ))" >> "$LOG"
echo "exit=$code seconds=$(( $(date +%s) - start ))"
