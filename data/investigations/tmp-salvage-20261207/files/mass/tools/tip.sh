#!/bin/bash
# tip.sh <probe> <outdir> <label=knobs>... : grab at the area centroid after 220/260/300/360 drop frames; drag line (min h/w <1 = tipped)
P=$1; O=$2; shift 2; R=~/Documents/Dev/BalloonSpace
mkdir -p $O
for spec in "$@"; do L=${spec%%=*}; K=${spec#*=}; [ "$K" = "-" ] && K=""
  for n in 220 260 300 360; do
    ( env BS_KNOBS="$K" BS_GRAB_AT=area BS_DROP_FRAMES=$n $P $R $O/$L-$n-d 0.6 0.4 3 0 feel > $O/$L-$n.log 2>&1; rm -rf $O/$L-$n-d ) &
  done
done; wait
for spec in "$@"; do L=${spec%%=*}
  for n in 220 260 300 360; do f=$O/$L-$n.log
    echo "[$L $n] $(grep 'current area-centroid drag:' $f | sed -E 's/.*lag mean ([0-9.]+).*overshoot ([-0-9.]+) mm, settle after stop ([0-9.]+) s, swing after release ([0-9.]+) mm, max floor clearance while held ([0-9.]+) mm, min h.w while moving ([0-9.]+)/lag \1 over \2 settle \3 swing \4 clear \5 minhw \6/')"
  done
done
