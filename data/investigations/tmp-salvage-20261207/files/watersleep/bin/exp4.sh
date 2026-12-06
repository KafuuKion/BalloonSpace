#!/bin/bash
# exp4: wet gate/press/pure dumps (ssf1 ssfp1 vs + crush1 liq1 lss1) with spike scans; targeted suites
T=$TMPDIR/balloonspace-claude/watersleep; R=$T/bin/run_filter.sh; P=$T/logs/exp4.progress
VS=$TMPDIR/balloonspace-claude/tools/visible-spike
dump() { # tag env...
  local t=$1; shift; local O=$T/outlines/$t; rm -rf $O; mkdir -p $O
  env "$@" WETSETTLE_OUTLINES=$O $R dumps-$t 'WaterSleepGateDumps'
  (cd $O && $VS scan *.bsol --csv $O > $O/scan.txt 2>&1); rm -f $O/*.bsol
  echo "dumps $t $(tail -1 $T/logs/dumps-$t.log)" >> $P
}
dump a WETSETTLE_SSF=1 WETSETTLE_SSFP=1
dump b WETSETTLE_SSF=1 WETSETTLE_SSFP=1 WS_CRUSH=1 WS_LIQ=1 WS_LSS=1
$R suites 'WaterPuffReproTests|RetreatFlickerHysteresisTests|SqueezeReleaseThresholdTests|RetreatTests|RetreatRestoreTests|RetreatStackedOverlapTests|RetreatLocalWidthTests|LiquidOutflowTests|LiquidCommandTests'
echo "suites $(tail -1 $T/logs/suites.log)" >> $P
echo EXP4DONE >> $P
