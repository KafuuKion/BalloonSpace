#!/bin/bash
# sdp.sh <out> <family> <scen> <frames a-b> <posranges a-b/c-d> [knobs]: stage dump with per-stage positions
K=$TMPDIR/balloonspace-claude/knotneedle
O=$K/sd/$1; mkdir -p $O
P=${PROBE:-$K/build/release/sidepress-probe}
env BS_KNOBS="$6" BS_REQJ_FAMILIES=$2 BS_REQJ_SCEN=$3 BS_STAGEDUMP=$2:$3:$4 BS_STAGEPOS="$5" $P ~/Documents/Dev/BalloonSpace $O 0.6 0.4 3 0 reqj > $O/full.log 2>&1
echo "EXIT $?" >> $O/full.log
grep "^stagepos f" $O/full.log > $O/pos.log; grep "^stagedump" $O/full.log > $O/st.log; wc -l $O/pos.log
