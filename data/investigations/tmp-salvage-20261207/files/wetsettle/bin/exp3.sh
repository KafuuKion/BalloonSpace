#!/usr/bin/env bash
W=$TMPDIR/balloonspace-claude/wetsettle
WETSETTLE_LATEFRIC=1 WETSETTLE_FAMILIES=round,heart WETSETTLE_VARIANTS=pure,mixed,dryre,dry WETSETTLE_OUT=$W/out/latefric $W/bin/run_filter.sh latefric 'WetSettleDiagTests/settleTrace' testbase
echo EXP3DONE
