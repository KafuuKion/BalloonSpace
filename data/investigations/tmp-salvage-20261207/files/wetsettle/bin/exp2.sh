#!/usr/bin/env bash
W=$TMPDIR/balloonspace-claude/wetsettle
WETSETTLE_K1=1 WETSETTLE_FAMILIES=round,heart WETSETTLE_VARIANTS=pure,mixed,dryre WETSETTLE_OUT=$W/out/k1 $W/bin/run_filter.sh k1 'WetSettleDiagTests/settleTrace' testbase
WETSETTLE_K1=1 WETSETTLE_POS=1 WETSETTLE_FAMILIES=round,heart WETSETTLE_VARIANTS=pure,mixed WETSETTLE_OUT=$W/out/k1pos $W/bin/run_filter.sh k1pos 'WetSettleDiagTests/settleTrace' testbase
echo EXP2DONE
