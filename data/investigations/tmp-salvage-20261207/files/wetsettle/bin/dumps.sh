#!/usr/bin/env bash
# dumps.sh <mode>...: gate/press/pure-water route BSOL dumps with PhysicsWorld.substepStaticFriction=<mode>, spike scans
W=$TMPDIR/balloonspace-claude/wetsettle
VS=$TMPDIR/balloonspace-claude/tools/visible-spike
for m in "$@"; do
  O=$W/outlines/ssf$m; rm -rf $O; mkdir -p $O
  WETSETTLE_SSF=$m WETSETTLE_OUTLINES=$O $W/bin/run_filter.sh dumps-ssf$m 'WetSettleGateDumps' testbase
  (cd $O && $VS scan *.bsol --csv $O > $O/scan.txt 2>&1)
  rm -f $O/*.bsol
  echo "dumps $m" >> $W/logs/dumps.progress
done
echo DUMPSDONE >> $W/logs/dumps.progress
