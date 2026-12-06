#!/bin/bash
# usage: pileab.sh <probe> <outroot> "<layouts>" <label=knobs> ...   (60 s settle, 10 balloons)
B=$1; O=$2; LS=$3; shift 3; R=~/Documents/Dev/BalloonSpace
for spec in "$@"; do L=${spec%%=*}; K=${spec#*=}; [ "$K" = "-" ] && K=""
  for lay in $LS; do mkdir -p $O/$L-L$lay
    ( BS_KNOBS=$K BS_DRAG_LAYOUT=$lay BS_DRAG_SETTLE=${SETTLE:-60} BS_DRAG_SKIP=1 $B $R $O/$L-L$lay 0.6 0.4 3 0 drag10 > $O/$L-L$lay/log.txt 2>&1 ) &
  done
done
wait
for spec in "$@"; do L=${spec%%=*}; printf "%-14s" $L
  for lay in $LS; do f=$O/$L-L$lay/log.txt
    printf " L%s:%s/%s" $lay "$(grep 'last settle' $f | grep -o '(z)' | wc -l | tr -d ' ')" "$(grep 'last settle' $f | grep -oE '[0-9]+\.[0-9]+' | sort -g | tail -1)"
  done; echo
done
