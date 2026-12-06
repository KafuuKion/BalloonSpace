#!/bin/bash
# q3.sh <label> <knobs> [families] [scens]: quick run (outlines) + scan for a few families/scenarios
K=$TMPDIR/balloonspace-claude/knotneedle
P=${PROBE:-$K/build/release/sidepress-probe}
O=$K/q/$1; mkdir -p $O/ol $O/vsp
env BS_KNOBS="$2" BS_REQJ_FAMILIES=${3:-heart,rabbit-cookie,treble} BS_REQJ_SCEN=${4:-cycle} BS_OUTLINES=$O/ol $P ~/Documents/Dev/BalloonSpace $O/g 0.6 0.4 3 0 reqj > $O/log.txt 2>&1
echo "EXIT $?" >> $O/log.txt
$K/tools/visible-spike scan $O/ol/*.bsol --csv $O/vsp > $O/scan.txt 2>&1
