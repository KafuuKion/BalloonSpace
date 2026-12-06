#!/bin/bash
# exp2: dry creep: deep partial deflate, refill puff count, rest-gated hold (ssf=3)
T=$TMPDIR/balloonspace-claude/watersleep; R=$T/bin/run_filter.sh; P=$T/logs/exp2.progress
WS_DEFL=17 WS_CRUSH=2 WETSETTLE_VARIANTS=drydef WETSETTLE_OUT=$T/out/drydef17 $R drydef17 'WaterSleepDiagTests/settleTrace'; echo "drydef17 $(tail -1 $T/logs/drydef17.log)" >> $P
WETSETTLE_SSF=3 WETSETTLE_SSFP=1 WS_CRUSH=2 WETSETTLE_VARIANTS=dryre,air WETSETTLE_OUT=$T/out/ssf3p1 $R ssf3p1 'WaterSleepDiagTests/settleTrace'; echo "ssf3p1 $(tail -1 $T/logs/ssf3p1.log)" >> $P
WETSETTLE_SSF=3 WS_CRUSH=2 WETSETTLE_VARIANTS=dryre WETSETTLE_OUT=$T/out/ssf3p0 $R ssf3p0 'WaterSleepDiagTests/settleTrace'; echo "ssf3p0 $(tail -1 $T/logs/ssf3p0.log)" >> $P
WS_REPUFF=4 WS_CRUSH=2 WETSETTLE_FAMILIES=round,heart,treble WETSETTLE_VARIANTS=dryre WETSETTLE_OUT=$T/out/repuff4 $R repuff4 'WaterSleepDiagTests/settleTrace'; echo "repuff4 $(tail -1 $T/logs/repuff4.log)" >> $P
WS_REPUFF=8 WS_CRUSH=2 WETSETTLE_FAMILIES=round,heart,treble WETSETTLE_VARIANTS=dryre WETSETTLE_OUT=$T/out/repuff8 $R repuff8 'WaterSleepDiagTests/settleTrace'; echo "repuff8 $(tail -1 $T/logs/repuff8.log)" >> $P
echo EXP2DONE >> $P
