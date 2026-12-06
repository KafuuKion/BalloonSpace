#!/bin/bash
# tbuild.sh <state: base|A|C> : put the perf3 worktree in that state and build + run the release tests into $P3/tbuild-<base|new>
#   base: 2160cf31 sources + P3WetHashTests (no validator change, no WetOutlineValidatorTests)
#   A:    validator with the P3 cross-check + WetOutlineValidatorTests + P3WetHashTests
#   C:    committed sources (HEAD) + P3WetHashTests
P3=$TMPDIR/balloonspace-claude/perf3; W=~/Documents/Dev/BalloonSpace/data/worktrees/perf3
T=$W/Tests/BalloonCoreTests; F=$W/Sources/BalloonCore/FixedDepthHydrostatic.swift
cd $W || exit 1
case $1 in
  base) git checkout -q 2160cf31 -- Sources/BalloonCore/FixedDepthHydrostatic.swift; rm -f $T/WetOutlineValidatorTests.swift; S=tbuild-base ;;
  A) cp $P3/patches/FixedDepthHydrostatic.xcheck.swift $F; cp $P3/patches/WetOutlineValidatorTests.swift $T/; S=tbuild-new ;;
  C) S=tbuild-new ;;
  *) echo "state?"; exit 1 ;;
esac
cp $P3/tools/P3WetHashTests.swift $T/
git status --short
t0=$(date +%s)
BALLOON_SWIFTPM_SCRATCH_PATH=$P3/$S BALLOON_TEST_JOBS=3 BS_P3_WET=1 BS_P3_XCHECK=1 \
  bash scripts/dev/run_release_tests.sh --filter "WetOutlineValidatorTests|P3WetHashTests" > $P3/tbuild-$1.log 2>&1
echo "state $1 rc=$? secs=$(( $(date +%s) - t0 ))"
grep -E "error:|\[p3wet\]|\[wet-outline\]|\[p3xcheck\]|Test run with|passed after|failed after|issue" $P3/tbuild-$1.log | grep -v "^.*warning" | tail -25
