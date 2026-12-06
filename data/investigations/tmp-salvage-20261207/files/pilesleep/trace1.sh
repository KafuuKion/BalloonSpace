#!/bin/bash
# trace1.sh <probe> <out> <N> <layout> <settle> <PILESTAGE spec>  [knobs via BS_KNOBS env]
B=$1; O=$2; N=$3; L=$4; S=$5; SPEC=$6
R=~/Documents/Dev/BalloonSpace/data/worktrees/pilesleep
BS_PILESTAGE="$SPEC" BS_DRAG_LAYOUT=$L BS_DRAG_SETTLE=$S BS_DRAG_TRACE=1 BS_DRAG_SKIP=1 "$B" "$R" "$O.d" 0.6 0.4 3 0 drag$N 2>&1 | grep -v '^{' > "$O.txt"
echo "EXIT ${PIPESTATUS[0]}" >> "$O.txt"; rm -rf "$O.d"
