#!/usr/bin/env bash
W=$TMPDIR/balloonspace-claude/wetsettle
WETSETTLE_FAMILIES=round,heart WETSETTLE_VARIANTS=air,dryre WETSETTLE_OUT=$W/out/base3 $W/bin/run_filter.sh exp1-base 'WetSettleDiagTests/settleTrace' testbase
WETSETTLE_FRIC=1 WETSETTLE_FAMILIES=round,heart WETSETTLE_VARIANTS=pure,air,dryre,dry,mixed WETSETTLE_OUT=$W/out/fric $W/bin/run_filter.sh exp1-fric 'WetSettleDiagTests/settleTrace' testbase
echo EXP1DONE
