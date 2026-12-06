#!/bin/bash
# qsp.sh <probe> <label> <knobs>: gdonut press speed 0.5 at gaps 0.6/0.65/0.7 and heart side press gap 0.8 at
# 0.3/0.4/0.5: seam mean/max/samples and max centroid jump per run. 6 processes in parallel.
P=$1; L=$2; KN=$3
K=$TMPDIR/balloonspace-claude/knotneedle
O=$K/qsp/$L; rm -rf "${O:?}"; mkdir -p $O
R=~/Documents/Dev/BalloonSpace
sp() { d=$O/$1-$2-$3; mkdir -p $d; env BS_KNOBS="$KN" $P $R $d $2 $3 3 0.42 $1 > $d.log 2>&1; }
sp gdonut-press 0.6 0.5 & sp gdonut-press 0.65 0.5 & sp gdonut-press 0.7 0.5 &
sp heart 0.8 0.3 & sp heart 0.8 0.4 & sp heart 0.8 0.5 &
wait
for f in $O/*.log; do echo "$L $(basename $f .log): $(grep -o 'seam jag (hold) mean [0-9.]* mm, max [0-9.]* mm over [0-9]*' $f | sed 's/seam jag (hold) //') | $(grep -o 'max per-frame centroid jump [0-9.]* m ([0-9.]* pt)' $f | sed 's/max per-frame centroid //') $(grep -o 'Fatal.*' $f)"; done
