#!/bin/bash
# step1.sh: re-score existing default-off options with the visible-spike measure (base probe).
K=$TMPDIR/balloonspace-claude/knotneedle
P=$K/base/release/sidepress-probe
V=$K/tools/vscore.sh
mkdir -p $K/s1
bash $V $P $K/s1/thrwhole "thrwhole=1" > $K/s1/thrwhole.out 2>&1 &
bash $V $P $K/s1/asarc8 "asarc=1,areasmooth=8" > $K/s1/asarc8.out 2>&1 &
wait
echo STEP1DONE $(date +%H:%M)
