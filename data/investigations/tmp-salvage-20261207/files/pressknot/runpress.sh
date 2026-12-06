#!/bin/bash
# runpress.sh <probe> <outdir> <families> <scenarios> [knobs]
# Runs reqj press/pull scenarios with BS_PRESSTRACE=1, one process per family.
P=$1; O=$2; FAM=$3; SC=$4; K=$5
R=~/Documents/Dev/BalloonSpace/data/worktrees/pressknot
mkdir -p "$O"
for f in ${FAM//,/ }; do
  ( env BS_PRESSTRACE=1 BS_REQJ_FAMILIES=$f BS_REQJ_SCEN=$SC ${K:+BS_KNOBS=$K} "$P" "$R" "$O/$f" 0.6 0.4 3 0 reqj > "$O/$f.out" 2>&1 ) &
done
wait
echo done "$O"
