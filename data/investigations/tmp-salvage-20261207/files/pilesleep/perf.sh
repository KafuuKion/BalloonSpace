#!/bin/bash
# perf.sh <rounds> : alternate base/new many20, serial thread CPU and wall clock
P=$TMPDIR/balloonspace-claude/pilesleep; R=~/Documents/Dev/BalloonSpace/data/worktrees/pilesleep
for r in $(seq 1 $1); do
  for v in base new; do
    if [ $v = base ]; then B=$P/probe-base0; K=""; else B=$P/bin/probe-v8; K="bfavg=3,deepv=2,cornerrows=1"; fi
    d=$P/out/perf-$v; rm -rf $d
    w=$(BS_WALLCLOCK=1 BS_KNOBS="$K" $B $R $d 0.6 0.4 3 0 many20 2>&1 | grep "balloons (" | sed 's/.*physics CPU //')
    rm -rf $d
    s=$(BS_KNOBS="${K:+$K,}parmin=1000" $B $R $d 0.6 0.4 3 0 many20 2>&1 | grep "balloons (" | sed 's/.*physics CPU //')
    rm -rf $d
    echo "r$r $v wall: $w | serial cpu: $s"
  done
done
