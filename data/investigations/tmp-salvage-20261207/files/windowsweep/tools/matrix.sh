#!/bin/bash
# matrix.sh <probe> <outroot> [knobs] [extra env assignments...]: wsweep matrix, 7 families in parallel, outlines scanned then deleted
P=$1; O=$2; K=${3:-}; shift 3 2>/dev/null
VS=$TMPDIR/balloonspace-claude/tools/visible-spike
R=~/Documents/Dev/BalloonSpace
rm -rf $O; mkdir -p $O/ol $O/vsp
for f in ${BS_WS_FAMILIES:-round heart donut bunny notes rabbit-cookie treble}; do
  ( env BS_KNOBS="$K" "$@" BS_WS_FAMILIES=$f BS_OUTLINES=$O/ol $P $R $O/x-$f 0.6 0.4 3 0 wsweep > $O/m-$f.csv 2> $O/m-$f.err; echo "EXIT $?" >> $O/m-$f.err ) &
done
wait
grep -h "^family" $O/m-*.csv | head -1 > $O/all.csv; for f in $O/m-*.csv; do grep -v "^knobs\|^family" $f >> $O/all.csv; done
for f in ${BS_WS_FAMILIES:-round heart donut bunny notes rabbit-cookie treble}; do ( $VS scan $O/ol/$f-*.bsol --csv $O/vsp > $O/scan-$f.txt 2>&1 ) & done; wait; cat $O/scan-*.txt > $O/scan.txt
rm -rf $O/ol $O/x-*
echo ALLDONE $(date +%H:%M)
