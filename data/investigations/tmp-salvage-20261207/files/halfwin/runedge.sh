#!/bin/bash
# runedge.sh <probe> <tag> <knobs> [heights]: edge matrix (X 1.2 and 2.05, dir 1, travels 0.1,0.4,0.9,2.5, g 0,1, 7 families)
P=$1; tag=$2; knobs=$3; hs=${4:-full,partial}; D=$TMPDIR/balloonspace-claude/halfwin/edge
WT=~/Documents/Dev/BalloonSpace/data/worktrees/halfwin
for x in 1.2 2.05; do
  env BS_KNOBS="$knobs" BS_WS_MOTION=edge BS_WS_DIR=1 BS_WS_X=$x BS_WS_TRAVEL=0.1,0.2,0.4,0.9,2.5 BS_WS_HEIGHT=$hs BS_WS_GRAVITY=0,1 \
    $P $WT $D/out-$tag-$x 0.6 0.4 3 0 wsweep > $D/$tag-$x.csv 2> $D/$tag-$x.err &
done
wait
echo done > $D/$tag.done
