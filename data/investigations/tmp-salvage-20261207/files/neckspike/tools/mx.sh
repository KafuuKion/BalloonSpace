#!/bin/bash
# mx.sh <rpop|wsweep> <probe> <label> [knobs]: scripts/dev/gates/matrix.sh into $N/gates/<mode>-<label>, then its summary.
N=$TMPDIR/balloonspace-claude/neckspike
R=~/Documents/Dev/BalloonSpace/data/worktrees/neckspike
M=$1; P=$2; L=$3; K=${4:-}
export BS_GATE_TMP=$N/gates VISIBLE_SPIKE=$N/gates/tools/visible-spike
$R/scripts/dev/gates/matrix.sh $M $P $N/gates/$M-$L "$K" > $N/gates/$M-$L.log 2>&1
python3 $R/scripts/dev/gates/$M-summ.py $N/gates/$M-$L > $N/gates/$M-$L.summ.txt 2>&1
echo "$M $L done $(date +%H:%M)"
