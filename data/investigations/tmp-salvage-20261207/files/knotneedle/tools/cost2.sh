#!/bin/bash
# cost.sh <newProbe> <knobs> [reps]: alternating timing, one process at a time: base, new off, new on.
K=$TMPDIR/balloonspace-claude/knotneedle
B=/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/e-frozen/release/sidepress-probe; N=$1; KN=$2; R=${3:-3}
O=$K/cost; mkdir -p $O
for r in $(seq 1 $R); do
  for mode in many3 many20; do
    for v in base off on; do
      P=$N; KK=""; [ $v = base ] && P=$B; [ $v = on ] && KK="$KN"
      env BS_KNOBS="$KK" $P ~/Documents/Dev/BalloonSpace $O/run 0.6 0.4 3 0 $mode 2>/dev/null | grep -o "physics CPU [0-9.]* ms/frame mean" | sed "s/^/$mode $v r$r /"
    done
  done
  for v in base off on; do
    P=$N; KK=""; [ $v = base ] && P=$B; [ $v = on ] && KK="$KN"
    env BS_KNOBS="$KK" $P ~/Documents/Dev/BalloonSpace $O/sp 0.6 0.4 3 0.42 heart 2>/dev/null | grep -o "thread CPU [0-9.]* ms/frame mean" | sed "s/^/sidepress-heart-0.6 $v r$r /"
  done
done
