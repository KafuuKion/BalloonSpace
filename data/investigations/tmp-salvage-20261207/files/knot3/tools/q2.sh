#!/bin/bash
# q2.sh <probe> <label> <knobs>: quick round-2 check. rabbit-cookie/heart/treble cycle+wrest with outlines and
# visible-spike scan; heart side press gap 0.8 (3 speeds) and gdonut press speed 0.5 (gaps 0.6/0.7) seam/jump.
P=$1; L=$2; KN=$3
K=$TMPDIR/balloonspace-claude/knotneedle
O=$K/q2/$L; rm -rf "${O:?}"; mkdir -p $O/ol $O/vsp
R=~/Documents/Dev/BalloonSpace
( env BS_KNOBS="$KN" BS_REQJ_FAMILIES=rabbit-cookie,heart,treble BS_REQJ_SCEN=cycle BS_OUTLINES=$O/ol $P $R $O/g1 0.6 0.4 3 0 reqj > $O/log1.txt 2>&1; echo "EXIT $?" >> $O/log1.txt ) &
( env BS_KNOBS="$KN" BS_REQJ_FAMILIES=rabbit-cookie,heart,treble BS_REQJ_SCEN=wrest BS_OUTLINES=$O/ol $P $R $O/g2 0.6 0.4 3 0 reqj > $O/log2.txt 2>&1; echo "EXIT $?" >> $O/log2.txt ) &
sp() { d=$O/sp-$1-$2-$3; mkdir -p $d; env BS_KNOBS="$KN" $P $R $d $2 $3 3 0.42 $1 > $d.log 2>&1; }
sp heart 0.8 0.3 & sp heart 0.8 0.4 &
wait
sp heart 0.8 0.5 & sp gdonut-press 0.6 0.5 & sp gdonut-press 0.7 0.5 &
wait
$K/tools/visible-spike scan $O/ol/*.bsol --csv $O/vsp > $O/scan.txt 2>&1
grep -h "EXIT\|Fatal" $O/log*.txt | tr '\n' ' '; echo
for f in $O/sp-*.log; do echo "$(basename $f .log): $(grep -o 'seam jag (hold) mean [0-9.]* mm, max [0-9.]* mm over [0-9]*' $f) | $(grep -o 'max per-frame centroid jump [0-9.]* m ([0-9.]* pt)' $f) | $(grep -o 'Fatal.*' $f)"; done
