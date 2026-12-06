#!/bin/bash
# edgespk.sh <probe> <tag> <knobs>: edge set with outline spike scan (matrix.sh wsweep), X 2.05 then 1.2
H=$TMPDIR/balloonspace-claude/halfwin; G=~/Documents/Dev/BalloonSpace/data/worktrees/halfwin/scripts/dev/gates
export BS_GATE_TMP=$H/gates VISIBLE_SPIKE=$TMPDIR/balloonspace-gates/tools/visible-spike
for x in 2.05 1.2; do
  $G/matrix.sh wsweep $1 $H/gates/es-$2-$x "$3" BS_WS_MOTION=edge BS_WS_DIR=1 BS_WS_X=$x BS_WS_TRAVEL=0.1,0.2,0.4,0.9,2.5 BS_WS_HEIGHT=full,partial BS_WS_GRAVITY=0,1 > $H/gates/es-$2-$x.log 2>&1
done
echo done > $H/gates/es-$2.done
