#!/bin/bash
# round2.sh: scoped floor variants, full vscore, two at a time (probe-v5)
K=$TMPDIR/balloonspace-claude/knotneedle
P=$K/probe-v5
V=$K/tools/vscore.sh
bash $V $P $K/vs/w-s8 "mfloor=1,mfloorat=3,mfloorsp=8" > $K/vs/w-s8.out 2>&1 &
bash $V $P $K/vs/w-s8a2 "mfloor=1,mfloorat=2,mfloorsp=8" > $K/vs/w-s8a2.out 2>&1 &
wait
bash $V $P $K/vs/w-s4 "mfloor=1,mfloorat=3,mfloorsp=4" > $K/vs/w-s4.out 2>&1 &
bash $V $P $K/vs/w-s12 "mfloor=1,mfloorat=3,mfloorsp=12" > $K/vs/w-s12.out 2>&1 &
wait
bash $V $P $K/vs/wp-s8 "mfloor=1,mfloorat=3,mfloorsp=8,mfloorscope=2" > $K/vs/wp-s8.out 2>&1
echo ROUND2DONE $(date +%H:%M)
