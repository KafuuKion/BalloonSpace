#!/bin/bash
# usage: loadab.sh <probe> <ckpt> <outroot> <label=knobs> ...   (SETTLE s from the saved pile, default 20; drag10)
B=$1; C=$2; O=$3; shift 3; R=~/Documents/Dev/BalloonSpace; N=${N:-10}
for spec in "$@"; do L=${spec%%=*}; K=${spec#*=}; [ "$K" = "-" ] && K=""
  mkdir -p $O/$L
  ( BS_KNOBS=$K BS_PILE_LOAD=$C BS_DRAG_TRACE=1 BS_DRAG_SETTLE=${SETTLE:-20} BS_DRAG_SKIP=1 $B $R $O/$L 0.6 0.4 3 0 drag$N > $O/$L/log.txt 2>&1 ) &
done
wait
for spec in "$@"; do L=${spec%%=*}; f=$O/$L/log.txt
  printf "%-12s asleep %s, fastest %s mm/s | %s\n" $L "$(grep 'last settle' $f | grep -o '(z)' | wc -l | tr -d ' ')" \
    "$(grep 'last settle' $f | grep -oE '[0-9]+\.[0-9]+' | sort -g | tail -1)" "$(grep 'last settle' $f | cut -c48-400)"
done
