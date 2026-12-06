#!/bin/bash
# usage: pilen.sh <probe> <outroot> <N> "<layouts>" <label=knobs> ...   (60 s settle, N balloons: dragN)
B=$1; O=$2; N=$3; LS=$4; shift 4; R=~/Documents/Dev/BalloonSpace
for spec in "$@"; do L=${spec%%=*}; K=${spec#*=}; [ "$K" = "-" ] && K=""
  for lay in $LS; do mkdir -p $O/$L-N$N-L$lay
    ( BS_KNOBS=$K BS_DRAG_LAYOUT=$lay BS_DRAG_SETTLE=${SETTLE:-60} BS_DRAG_SKIP=1 $B $R $O/$L-N$N-L$lay 0.6 0.4 3 0 drag$N > $O/$L-N$N-L$lay/log.txt 2>&1 ) &
  done
done
wait
for spec in "$@"; do L=${spec%%=*}; printf "%-10s N%-3s" $L $N; tot=0
  for lay in $LS; do f=$O/$L-N$N-L$lay/log.txt
    z=$(grep 'last settle' $f | grep -o '(z)' | wc -l | tr -d ' ')
    printf " L%s:%s/%s" $lay "$z" "$(grep 'last settle' $f | grep -oE '[0-9]+\.[0-9]+' | sort -g | tail -1)"
    [ "$z" = "$N" ] && tot=$((tot+1))
  done; echo "  all-asleep $tot"
done
