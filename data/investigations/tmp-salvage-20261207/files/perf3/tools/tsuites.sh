#!/bin/bash
# tsuites.sh <base|new> <label> [env...] : run the six water suites (or SUITES=<filter>) on the built tests (skip build); summary of results
P3=$TMPDIR/balloonspace-claude/perf3; W=~/Documents/Dev/BalloonSpace/data/worktrees/perf3
S=tbuild-$1; L=$2; shift 2
cd $W || exit 1
t0=$(date +%s)
env "$@" BALLOON_SWIFTPM_SCRATCH_PATH=$P3/$S bash scripts/dev/run_release_tests.sh --skip-build \
  --filter "${SUITES:-WaterPuffReproTests|ProductionReproTests|HydrostaticsTests|LiquidCommandTests|LiquidOutflowTests|WaterGrabTests}" > $P3/suites-$L.log 2>&1
echo "suites $L ($1) rc=$? secs=$(( $(date +%s) - t0 ))"
grep -E "Test run with|\[p3xcheck\]" $P3/suites-$L.log | tail -3
grep -E "✘ Test .*(failed|recorded)|Test .* failed after" $P3/suites-$L.log | sed -E 's/ after [0-9.]+ seconds.*//' | sort -u > $P3/suites-$L.failed.txt
echo "failed tests: $(wc -l < $P3/suites-$L.failed.txt)"
