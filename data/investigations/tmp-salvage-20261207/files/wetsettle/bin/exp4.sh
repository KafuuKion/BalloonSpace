#!/usr/bin/env bash
W=$TMPDIR/balloonspace-claude/wetsettle
WETSETTLE_SSF=1 WETSETTLE_OUT=$W/out/ssf1 $W/bin/run_filter.sh ssf1 'WetSettleDiagTests/settleTrace' testbase
echo EXP4DONE
