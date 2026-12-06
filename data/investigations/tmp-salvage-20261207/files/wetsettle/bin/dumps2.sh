#!/usr/bin/env bash
# dumps2.sh <ssfm>...: gate/press/pure dumps with substepStaticFriction=1 and substepStaticFrictionMouth=<ssfm>, spike scans; then the regression test
W=$TMPDIR/balloonspace-claude/wetsettle
VS=$TMPDIR/balloonspace-claude/tools/visible-spike
for m in "$@"; do
  O=$W/outlines/ssf1m$m; rm -rf $O; mkdir -p $O
  WETSETTLE_SSF=1 WETSETTLE_SSFM=$m WETSETTLE_OUTLINES=$O $W/bin/run_filter.sh dumps-ssf1m$m 'WetSettleGateDumps' testbase
  (cd $O && $VS scan *.bsol --csv $O > $O/scan.txt 2>&1)
  rm -f $O/*.bsol
  echo "dumps m$m" >> $W/logs/dumps2.progress
done
echo DUMPSDONE >> $W/logs/dumps2.progress
