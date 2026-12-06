#!/bin/bash
# tknob.sh <probe> <pairs> <knobs>: many20 serial thread CPU (parbody=0) and many20 wall (BS_WALLCLOCK=1),
# off vs knobs, alternating order; prints mean ms/frame per run and medians.
P=$1; K=$2; KN=$3; R=~/Documents/Dev/BalloonSpace; O=$TMPDIR/balloonspace-claude/pile3/timing; mkdir -p $O
one() { env "$@" $P $R $O/x 0.6 0.4 3 0 many20 2>&1 | grep "physics CPU" | sed -E 's/.*physics CPU ([0-9.]+) ms\/frame mean.*/\1/'; }
for p in $(seq 1 $K); do
  if [ $((p % 2)) = 1 ]; then order="off on"; else order="on off"; fi
  for v in $order; do
    if [ $v = off ]; then k="parbody=0"; kw=""; else k="parbody=0,$KN"; kw="$KN"; fi
    c=$(one BS_KNOBS=$k); w=$(one BS_WALLCLOCK=1 BS_KNOBS=$kw)
    echo "$p $v serialcpu $c wall $w load $(sysctl -n vm.loadavg | awk '{print $2}')"
  done
done
