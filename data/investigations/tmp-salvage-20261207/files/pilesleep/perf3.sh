#!/bin/bash
P=$TMPDIR/balloonspace-claude/pilesleep; R=~/Documents/Dev/BalloonSpace; cd $P
run() { d=$P/out/perf; rm -rf $d; echo "$1 [$2 $3] $(env $2 BS_KNOBS="$3" $P/bin/probe-$1 $R $d 0.6 0.4 3 0 drag20 2>&1 | grep '^drag20:' | sed 's/.*physics CPU //')"; rm -rf $d; }
uptime
for r in 1 2; do run b0 BS_WALLCLOCK=1 ""; run c1 BS_WALLCLOCK=1 bfavg=9,bfbody=50,deepv=2,cornerrows=1; done
for r in 1 2; do run b0 X=1 parmin=1000; run c1 X=1 bfavg=9,bfbody=50,deepv=2,cornerrows=1,parmin=1000; done
uptime
echo PERFDONE
