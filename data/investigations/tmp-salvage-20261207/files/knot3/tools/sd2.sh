#!/bin/bash
# sd2.sh <out> <frames> <watch> [knobs] -> full stage dump (all stages)
O=$TMPDIR/balloonspace-claude/scratch-AK/$1; rm -rf $O; mkdir -p $O
P=${PROBE:-$TMPDIR/balloonspace-claude/build/release/sidepress-probe}
env BS_KNOBS="$4" BS_REQJ_FAMILIES=${FAM:-heart} BS_REQJ_SCEN=cycle BS_STAGEDUMP=${FAM:-heart}:cycle:$2:$3 $P ~/Documents/Dev/BalloonSpace $O 0.6 0.4 3 0 reqj > $O/full.log 2>&1
grep "^stagedump f" $O/full.log > $O/st.log; wc -l $O/st.log
