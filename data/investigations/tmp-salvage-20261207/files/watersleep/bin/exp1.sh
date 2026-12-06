#!/bin/bash
# exp1: liquid surface sleep (lss 0/1), partial-deflate dry creep, stage audits of dry creep
T=$TMPDIR/balloonspace-claude/watersleep; R=$T/bin/run_filter.sh
WS_DEFL=6 WS_CRUSH=2 WETSETTLE_VARIANTS=drydef WETSETTLE_OUT=$T/out/drydef6 $R drydef6 'WaterSleepDiagTests/settleTrace'
echo "drydef6 $(tail -1 $T/logs/drydef6.log)" >> $T/logs/exp1.progress
WETSETTLE_SSF=1 WETSETTLE_SSFP=1 WS_CRUSH=2 WS_LIQ=1 WS_LSS=0 WETSETTLE_VARIANTS=pure,mixed WETSETTLE_OUT=$T/out/liq0 $R liq0 'WaterSleepDiagTests/settleTrace'
echo "liq0 $(tail -1 $T/logs/liq0.log)" >> $T/logs/exp1.progress
WETSETTLE_SSF=1 WETSETTLE_SSFP=1 WS_CRUSH=2 WS_LIQ=1 WS_LSS=1 WETSETTLE_VARIANTS=pure,mixed WETSETTLE_OUT=$T/out/liq1 $R liq1 'WaterSleepDiagTests/settleTrace'
echo "liq1 $(tail -1 $T/logs/liq1.log)" >> $T/logs/exp1.progress
WETSETTLE_FAMILIES=round,heart WETSETTLE_VARIANTS=dry,dryre,drydef WETSETTLE_OUT=$T/out/audit1 $R audit1 'WaterSleepDiagTests/stageAudit'
echo "audit1 $(tail -1 $T/logs/audit1.log)" >> $T/logs/exp1.progress
echo EXP1DONE >> $T/logs/exp1.progress
