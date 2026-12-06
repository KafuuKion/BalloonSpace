#!/bin/bash
# wetprof.sh <base|new> <label> [delay=25] [secs=20] : sample the test process running P3WetHashTests (wet route) into prof/<label>/sample.txt
P3=$TMPDIR/balloonspace-claude/perf3; W=~/Documents/Dev/BalloonSpace/data/worktrees/perf3
S=tbuild-$1; L=$2; D=${3:-25}; T=${4:-20}
O=$P3/prof/$L; rm -rf "$O"; mkdir -p "$O"
cd $W
( BS_P3_WET=1 BALLOON_SWIFTPM_SCRATCH_PATH=$P3/$S bash scripts/dev/run_release_tests.sh --skip-build --filter P3WetHashTests > $O/run.log 2>&1 ) &
sleep $D
pid=$(pgrep -nf "$S.*(xctest|testing-helper)")
echo "pid $pid: $(ps -o command= -p $pid | cut -c1-160)" > $O/pid.txt
sample $pid $T 1 -file $O/sample.txt >/dev/null 2>&1
wait
grep "\[p3wet\]" $O/run.log
