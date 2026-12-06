#!/usr/bin/env bash
# Usage: run_extra_tests.sh <label> [--skip-build]   other suites that touch the wet path
set -uo pipefail
label="$1"; shift
WT=~/Documents/Dev/BalloonSpace/data/worktrees/waterfix
OUT=$TMPDIR/balloonspace-claude/waterfix/logs
cd "$WT"
export BALLOON_SWIFTPM_SCRATCH_PATH=$TMPDIR/balloonspace-claude/waterfix/tests
export BALLOON_TEST_JOBS=2
scripts/dev/run_release_tests.sh "$@" --filter 'GasRegistryTests|OwnedRestoreBirthCapTests|GasNetworkTests' > "$OUT/extra-$label.log" 2>&1
echo "exit=$?" >> "$OUT/extra-$label.log"
