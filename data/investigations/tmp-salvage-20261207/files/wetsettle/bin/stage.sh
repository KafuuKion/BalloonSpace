#!/usr/bin/env bash
# stage.sh <tag> <ssfs> <ssfm>: settle traces (pure, mixed) + gate/press/pure dumps with substepStaticFriction=1,
# substepStaticFrictionStage=<ssfs>, substepStaticFrictionMouth=<ssfm>; spike scans
W=/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T/balloonspace-claude/wetsettle
VS=/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T/balloonspace-claude/tools/visible-spike
t=$1; s=$2; m=$3; export WETSETTLE_SSFP=${4:-0}
rm -rf $W/out/$t; mkdir -p $W/out/$t
WETSETTLE_SSF=1 WETSETTLE_SSFS=$s WETSETTLE_SSFM=$m WETSETTLE_OUT=$W/out/$t WETSETTLE_VARIANTS=pure,mixed $W/bin/run_filter.sh trace-$t 'settleTrace' testbase
echo "trace $t $(tail -1 $W/logs/trace-$t.log)" >> $W/logs/stage.progress
O=$W/outlines/$t; rm -rf $O; mkdir -p $O
WETSETTLE_SSF=1 WETSETTLE_SSFS=$s WETSETTLE_SSFM=$m WETSETTLE_OUTLINES=$O $W/bin/run_filter.sh dumps-$t 'WetSettleGateDumps' testbase
(cd $O && $VS scan *.bsol --csv $O > $O/scan.txt 2>&1)
rm -f $O/*.bsol
echo "dumps $t $(tail -1 $W/logs/dumps-$t.log)" >> $W/logs/stage.progress
