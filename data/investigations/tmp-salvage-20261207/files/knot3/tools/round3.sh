#!/bin/bash
# round3.sh: capped floor variants on v7 (vscore + seam), after c7 finishes
K=$TMPDIR/balloonspace-claude/knotneedle
P=$K/probe-v7
V=$K/tools/vscore.sh
until [ -s $K/vs/c7/catalogue.txt ]; do sleep 10; done
bash $V $P $K/vs/r3a "mfloor=0.8,mfloorat=3,mfloorsp=8" > $K/vs/r3a.out 2>&1 &
bash $V $P $K/vs/r3b "mfloor=1,mfloorat=3,mfloorsp=12" > $K/vs/r3b.out 2>&1 &
wait
export PROBE=$P
bash $K/tools/seamgrid.sh r3a "mfloor=0.8,mfloorat=3,mfloorsp=8" > $K/seam/r3a.txt 2>&1
bash $K/tools/seamgrid.sh r3b "mfloor=1,mfloorat=3,mfloorsp=12" > $K/seam/r3b.txt 2>&1
bash $V $P $K/vs/r3c "mfloor=0.8,mfloorat=3,mfloorsp=12" > $K/vs/r3c.out 2>&1 &
bash $K/tools/seamgrid.sh r3c "mfloor=0.8,mfloorat=3,mfloorsp=12" > $K/seam/r3c.txt 2>&1
wait
echo ROUND3DONE $(date +%H:%M)
