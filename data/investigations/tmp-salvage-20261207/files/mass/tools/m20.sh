#!/bin/bash
# m20.sh <probe> <pairs> <knobsB>: alternating many20 wall-clock (BS_WALLCLOCK=1), default vs knobsB; prints mean ms per run
P=$1; K=$2; KB=$3; R=~/Documents/Dev/BalloonSpace; W=$TMPDIR/balloonspace-claude/mass/r1/m20w; mkdir -p $W
one() { env BS_WALLCLOCK=1 BS_KNOBS="$2" $P $R $W/x 0.6 0.4 3 0 many20 2>&1 | grep -o 'physics CPU [0-9.]* ms/frame mean, [0-9.]* max' | awk -v v=$1 -v l="$(sysctl -n vm.loadavg | awk '{print $2}')" '{print v, $3, $6, "load", l}'; }
for p in $(seq 1 $K); do
  if [ $((p % 2)) = 1 ]; then one def ""; one cand "$KB"; else one cand "$KB"; one def ""; fi
done
rm -rf $W
