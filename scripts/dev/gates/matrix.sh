#!/bin/bash
# matrix.sh <rpop|wsweep> <probe> <outroot> [knobs] [extra env assignments...]: the retreat-pop (rpop) or
# window-sweep (wsweep) matrix, 7 families in parallel; outlines are scanned with visible-spike, then deleted.
# Summaries: python3 rpop-summ.py <outroot> or wsweep-summ.py <outroot>. Families: BS_RP_FAMILIES / BS_WS_FAMILIES.
# Example (thread V's slow rpop set): matrix.sh rpop $P $O "wallpinch=2" BS_RP_MOTION=cover,snap,push,squeeze2,lid BS_RP_LEAVE=0.003
source "$(dirname "$0")/common.sh"
MODE=$1; P=$2; O=$3; K=${4:-}; shift 4 2>/dev/null || shift $#
need_vs || exit 1
case $MODE in
  rpop) FAMS=${BS_RP_FAMILIES:-round heart donut bunny notes rabbit-cookie treble}; FV=BS_RP_FAMILIES ;;
  wsweep) FAMS=${BS_WS_FAMILIES:-round heart donut bunny notes rabbit-cookie treble}; FV=BS_WS_FAMILIES ;;
  *) echo "usage: matrix.sh <rpop|wsweep> <probe> <outroot> [knobs] [env...]"; exit 2 ;;
esac
FAMS=${FAMS//,/ }
rm -rf "${O:?}"; mkdir -p $O/ol $O/vsp
for f in $FAMS; do
  ( env BS_KNOBS="$K" "$@" $FV=$f BS_OUTLINES=$O/ol "$P" "$R" $O/x-$f 0.6 0.4 3 0 $MODE > $O/m-$f.csv 2> $O/m-$f.err; echo "EXIT $?" >> $O/m-$f.err ) &
done
wait
if [ $MODE = rpop ]; then
  grep -h "^C,family" $O/m-*.csv | head -1 > $O/cases.csv; grep -h "^C," $O/m-*.csv | grep -v "^C,family" >> $O/cases.csv
  grep -h "^R,family" $O/m-*.csv | head -1 > $O/rel.csv; grep -h "^R," $O/m-*.csv | grep -v "^R,family" >> $O/rel.csv
else
  grep -h "^family" $O/m-*.csv | head -1 > $O/all.csv; for f in $O/m-*.csv; do grep -v "^knobs\|^family" $f >> $O/all.csv; done
fi
for f in $FAMS; do ( "$VS" scan $O/ol/$f-*.bsol --csv $O/vsp > $O/scan-$f.txt 2>&1 ) & done; wait; cat $O/scan-*.txt > $O/scan.txt
rm -rf $O/ol $O/x-*
echo ALLDONE $(date +%H:%M)
