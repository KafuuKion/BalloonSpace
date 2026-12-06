#!/bin/bash
# usage: pilen.sh <probe> <outroot> "<Ns>" "<layouts>" <label=knobs> ...   (SETTLE s, default 60; N balloons: dragN)
# env: SAVE=1 saves each pile to <dir>/pile.ckpt; DIAG=1 adds BS_DRAG_TRACE+BS_SLEEPDIAG; EXTRA="VAR=val ..." more env.
B=$1; O=$2; NS=$3; LS=$4; shift 4; R=~/Documents/Dev/BalloonSpace/data/worktrees/pilenap
for spec in "$@"; do L=${spec%%=*}; K=${spec#*=}; [ "$K" = "-" ] && K=""
  for N in $NS; do for lay in $LS; do d=$O/$L-N$N-L$lay; mkdir -p $d
    ( env BS_KNOBS=$K BS_DRAG_LAYOUT=$lay BS_DRAG_SETTLE=${SETTLE:-60} BS_DRAG_SKIP=1 \
        ${SAVE:+BS_PILE_SAVE=$d/pile.ckpt} ${DIAG:+BS_DRAG_TRACE=1 BS_SLEEPDIAG=1} $EXTRA \
        $B $R $d 0.6 0.4 3 0 drag$N > $d/log.txt 2>&1 ) &
  done; done
done
wait
for spec in "$@"; do L=${spec%%=*}; for N in $NS; do printf "%-12s N%-3s" $L $N; tot=0
  for lay in $LS; do f=$O/$L-N$N-L$lay/log.txt
    z=$(grep 'last settle' $f | grep -o '(z)' | wc -l | tr -d ' ')
    printf " L%s:%s/%s" $lay "$z" "$(grep 'last settle' $f | grep -oE '[0-9]+\.[0-9]+' | sort -g | tail -1)"
    [ "$z" = "$N" ] && tot=$((tot+1))
  done; echo "  all-asleep $tot"
done; done
