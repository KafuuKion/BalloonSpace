#!/bin/bash
# sdp.sh <probe> <out> <family> <scen> <frames a-b> <posranges a-b/c-d> [knobs]: stage dump with per-stage positions
P=$1; O=$2; mkdir -p $O
env BS_KNOBS="$7" BS_REQJ_FAMILIES=$3 BS_REQJ_SCEN=$4 BS_STAGEDUMP=$3:$4:$5 BS_STAGEPOS="$6" $P ~/Documents/Dev/BalloonSpace $O 0.6 0.4 3 0 reqj > $O/full.log 2>&1
echo "EXIT $?" >> $O/full.log
grep "^stagepos f" $O/full.log > $O/pos.log; grep "^stagedump" $O/full.log > $O/st.log; wc -l < $O/pos.log
