#!/bin/bash
# ws1.sh <probe> <label> <knobs> [family motion travel height dir gravity]: one wsweep case with outlines, scanned.
N=$TMPDIR/balloonspace-claude/neckspike
R=~/Documents/Dev/BalloonSpace/data/worktrees/neckspike
VS=$N/gates/tools/visible-spike
P=$1; L=$2; K=$3; F=${4:-treble}; M=${5:-snap}; T=${6:-0.2}; H=${7:-full}; D=${8:--1}; G=${9:-0}
O=$N/ws1/$L; rm -rf $O; mkdir -p $O/ol $O/vsp
env BS_KNOBS="$K" BS_WS_FAMILIES=$F BS_WS_MOTION=$M BS_WS_TRAVEL=$T BS_WS_HEIGHT=$H BS_WS_DIR=$D BS_WS_GRAVITY=$G BS_OUTLINES=$O/ol "$P" "$R" $O/x 0.6 0.4 3 0 wsweep > $O/m.csv 2> $O/err.txt
echo "$L [$K] $("$VS" scan $O/ol/*.bsol --csv $O/vsp | tail -1)"
