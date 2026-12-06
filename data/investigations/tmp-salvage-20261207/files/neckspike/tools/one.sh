#!/bin/bash
# one.sh <probe> <label> <families> <scens> [knobs]: reqj run with outlines, visible-spike scan, mechA summary,
# bend-limit diagnosis lines. Output $N/one/<label>.
N=$TMPDIR/balloonspace-claude/neckspike
R=~/Documents/Dev/BalloonSpace/data/worktrees/neckspike
VS=$N/gates/tools/visible-spike
P=$1; L=$2; F=$3; S=$4; K=${5:-}
O=$N/one/$L; rm -rf $O; mkdir -p $O/ol $O/vsp
env BS_KNOBS="$K" BS_REQJ_FAMILIES=$F BS_REQJ_SCEN=$S BS_OUTLINES=$O/ol "$P" "$R" $O/g 0.6 0.4 3 0 reqj > $O/log.txt 2>&1
i=0; for b in $O/ol/*.bsol; do "$VS" scan $b --csv $O/vsp > $b.scan 2>&1 & i=$((i+1)); [ $((i % 6)) -eq 0 ] && wait; done; wait
echo "== $L [$K]"
MECHA=--fam python3 $N/tools/mechA.py $L:$O/vsp
grep -h 'FAILED\|bend limit' $O/log.txt | cut -c1-300
