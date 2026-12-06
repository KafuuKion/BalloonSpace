#!/bin/bash
# prof.sh <label> <probe> [delaySec=3] [sampleSec=4] [mode=many20] : sample the main run of a probe (wall clock mode)
P3=$TMPDIR/balloonspace-claude/perf3
L=$1; P=$2; D=${3:-3}; S=${4:-4}; M=${5:-many20}
R=~/Documents/Dev/BalloonSpace
O=$P3/prof/$L; rm -rf "${O:?}"; mkdir -p "$O/run"
env BS_WALLCLOCK=1 "$P" $R "$O/run" 0.6 0.4 3 0 $M > "$O/probe.log" 2>&1 &
pid=$!
sleep $D
echo "load $(sysctl -n vm.loadavg)" > "$O/load.txt"
sample $pid $S 1 -file "$O/sample.txt" >/dev/null 2>&1
wait $pid
tail -1 "$O/probe.log" | grep -v '^{' ; grep "physics CPU" "$O/probe.log"
