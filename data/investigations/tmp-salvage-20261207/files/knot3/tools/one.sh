#!/bin/bash
# one.sh <probe> <out> <families> <scens> [knobs] [extra env assignments...]: reqj subset with outlines + scan
P=$1; O=$2; F=$3; S=$4; K=${5:-}; shift 5 2>/dev/null
T=$TMPDIR/balloonspace-claude/tools/visible-spike
R=~/Documents/Dev/BalloonSpace
rm -rf $O; mkdir -p $O/ol $O/vsp
env "$@" BS_KNOBS="$K" BS_REQJ_FAMILIES=$F BS_REQJ_SCEN=$S BS_OUTLINES=$O/ol $P $R $O/g 0.6 0.4 3 0 reqj > $O/log.txt 2>&1
echo "EXIT $?" >> $O/log.txt
$T scan $O/ol/*.bsol --csv $O/vsp > $O/scan.txt 2>&1
echo SCANDONE >> $O/log.txt
