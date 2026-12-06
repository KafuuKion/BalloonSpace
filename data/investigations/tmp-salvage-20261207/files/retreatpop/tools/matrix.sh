#!/bin/bash
# matrix.sh <probe> <outroot> [knobs] [extra env assignments...]: rpop matrix, 7 families in parallel, outlines scanned then deleted
P=$1; O=$2; K=${3:-}; shift 3 2>/dev/null
VS=$TMPDIR/balloonspace-claude/tools/visible-spike
R=~/Documents/Dev/BalloonSpace
rm -rf $O; mkdir -p $O/ol $O/vsp
FAMS=${BS_RP_FAMILIES:-round heart donut bunny notes rabbit-cookie treble}
for f in $FAMS; do
  ( env BS_KNOBS="$K" "$@" BS_RP_FAMILIES=$f BS_OUTLINES=$O/ol $P $R $O/x-$f 0.6 0.4 3 0 rpop > $O/m-$f.csv 2> $O/m-$f.err; echo "EXIT $?" >> $O/m-$f.err ) &
done
wait
grep -h "^C,family" $O/m-*.csv | head -1 > $O/cases.csv; grep -h "^C," $O/m-*.csv | grep -v "^C,family" >> $O/cases.csv
grep -h "^R,family" $O/m-*.csv | head -1 > $O/rel.csv; grep -h "^R," $O/m-*.csv | grep -v "^R,family" >> $O/rel.csv
for f in $FAMS; do ( $VS scan $O/ol/$f-*.bsol --csv $O/vsp > $O/scan-$f.txt 2>&1 ) & done; wait; cat $O/scan-*.txt > $O/scan.txt
rm -rf $O/ol $O/x-*
echo ALLDONE $(date +%H:%M)
