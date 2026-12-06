#!/bin/bash
# t4.sh <name> <knobs> [families] [scen]: soft100 quick test with outlines + scan
S=$TMPDIR/balloonspace-claude/emptynotch; P=$S/build/release/sidepress-probe; VS=$TMPDIR/balloonspace-claude/tools/visible-spike
N=$1; K=$2; F=${3:-bunny,notes,treble,donut}; SC=${4:-soft100}
O=$S/t-$N; rm -rf "${O:?}"; mkdir -p $O/ol $O/vsp
env BS_KNOBS="$K" BS_REQJ_FAMILIES=$F BS_REQJ_SCEN=$SC BS_OUTLINES=$O/ol $P ~/Documents/Dev/BalloonSpace $O/out 0.6 0.4 3 0 reqj > $O/log.txt 2>&1
$VS scan $O/ol/*.bsol --csv $O/vsp > $O/scan.txt
