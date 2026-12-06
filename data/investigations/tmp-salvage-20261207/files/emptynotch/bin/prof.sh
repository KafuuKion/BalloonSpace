#!/bin/bash
S=$TMPDIR/balloonspace-claude/emptynotch; O=$S/cost; rm -rf "${O:?}/m-s"
env BS_KNOBS="wallgap=2.5" $S/build/release/sidepress-probe ~/Documents/Dev/BalloonSpace $O/m-s 0.6 0.4 3 0 many3 > $O/m-s.log 2>&1 &
P=$!
sleep 2
sample $P 3 -f $O/sample.txt > /dev/null 2>&1
wait $P
