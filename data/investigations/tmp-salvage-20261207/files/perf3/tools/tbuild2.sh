#!/bin/bash
# tbuild2.sh <state: base|A|C> : components() round. Put the perf3 worktree in that state, build + run the release tests into $P3/tbuild-<base|new>
#   base: ae66b163 FixedDepthHydrostatic.swift + P3WetHashTests (no WetTopologySweepTests)
#   A:    components() sweep with the P3 cross-check (patches/FDH.components-xcheck.swift) + WetTopologySweepTests + P3WetHashTests
#   C:    committed sources (HEAD) + P3WetHashTests
P3=$TMPDIR/balloonspace-claude/perf3; W=~/Documents/Dev/BalloonSpace/data/worktrees/perf3
T=$W/Tests/BalloonCoreTests; F=$W/Sources/BalloonCore/FixedDepthHydrostatic.swift
cd $W || exit 1
case $1 in
  base) git checkout -q ae66b163 -- Sources/BalloonCore/FixedDepthHydrostatic.swift; rm -f $T/WetTopologySweepTests.swift; S=tbuild-base ;;
  A) cp $P3/patches/FDH.components-xcheck.swift $F; cp $P3/patches/WetTopologySweepTests.swift $T/; S=tbuild-new ;;
  C) S=tbuild-new ;;
  *) echo "state?"; exit 1 ;;
esac
cp $P3/tools/P3WetHashTests.swift $T/
git status --short
t0=$(date +%s)
BALLOON_SWIFTPM_SCRATCH_PATH=$P3/$S BALLOON_TEST_JOBS=3 BS_P3_WET=1 BS_P3_XCHECK=1 \
  bash scripts/dev/run_release_tests.sh --filter "WetTopologySweepTests|WetOutlineValidatorTests|P3WetHashTests" > $P3/tbuild2-$1.log 2>&1
echo "state $1 rc=$? secs=$(( $(date +%s) - t0 ))"
grep -E "error:|\[p3wet\]|\[wet-topology\]|\[wet-outline\]|\[p3xcheck\]|Test run with|failed after" $P3/tbuild2-$1.log | tail -25
