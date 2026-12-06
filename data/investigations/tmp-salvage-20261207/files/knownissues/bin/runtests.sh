#!/bin/bash
# usage: runtests.sh <logname> <filter-regex>
cd ~/Documents/Dev/BalloonSpace/data/worktrees/knownissues || exit 1
LOG=$TMPDIR/balloonspace-claude/knownissues/logs/$1.log
BALLOON_SWIFTPM_SCRATCH_PATH=$TMPDIR/balloonspace-claude/knownissues/testbase BALLOON_TEST_JOBS=2 SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.sdk scripts/dev/run_release_tests.sh --filter "$2" > "$LOG" 2>&1
echo "exit=$?" >> "$LOG"
