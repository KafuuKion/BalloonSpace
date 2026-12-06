#!/bin/bash
# rp1.sh <probe> <label> <knobs> [family motion dir g D]: one rpop case, prints its C row
N=$TMPDIR/balloonspace-claude/neckspike
R=~/Documents/Dev/BalloonSpace/data/worktrees/neckspike
P=$1; L=$2; K=$3; F=${4:-rabbit-cookie}; M=${5:-cover}; D=${6:-1}; G=${7:-0}; DD=${8:-0.4}
O=$N/rp1/$L; rm -rf $O; mkdir -p $O
env BS_KNOBS="$K" BS_RP_FAMILIES=$F BS_RP_MOTION=$M BS_RP_DIR=$D BS_RP_GRAVITY=$G BS_RP_D_$M=$DD "$P" "$R" $O/x 0.6 0.4 3 0 rpop > $O/out.csv 2> $O/err.txt
echo "$L [$K] $(grep '^C,' $O/out.csv | grep -v family | cut -d, -f2-13,17-18)"
