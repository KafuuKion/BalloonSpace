#!/bin/bash
# usage: loadab.sh <probe> <outroot> "<pile dirs (N..-L..) under r/base>" <label=knobs> ...  (SETTLE s from the saved 60 s pile, default 20)
B=$1; O=$2; PS=$3; shift 3; R=~/Documents/Dev/BalloonSpace/data/worktrees/pilenap; PB=${PILEBASE:-$TMPDIR/balloonspace-claude/pilenap/r/base}
for spec in "$@"; do L=${spec%%=*}; K=${spec#*=}; [ "$K" = "-" ] && K=""
  for p in $PS; do N=${p%%-*}; N=${N#N}; d=$O/$L-$p; mkdir -p $d
    ( env BS_KNOBS=$K BS_PILE_LOAD=$PB/base-$p/pile.ckpt BS_DRAG_SETTLE=${SETTLE:-20} BS_DRAG_SKIP=1 BS_DRAG_TRACE=1 ${DIAG:+BS_SLEEPDIAG=1} $EXTRA \
        $B $R $d 0.6 0.4 3 0 drag$N > $d/log.txt 2>&1 ) &
  done
done
wait
for spec in "$@"; do L=${spec%%=*}; printf "%-12s" $L
  for p in $PS; do f=$O/$L-$p/log.txt; N=${p%%-*}; N=${N#N}
    z=$(grep 'last settle' $f | grep -o '(z)' | wc -l | tr -d ' ')
    t=$(grep '^t=' $f | awk -v n=$N '{c=gsub(/[0-9]+,/,"&")} {s=$0; sub(/\|.*/,"",s); m=split(s,a,","); } index(s,"[]")==0 && m==n {print $2; exit}')
    printf " %s:%s/%s@%s" $p "$z" "$(grep 'last settle' $f | grep -oE '[0-9]+\.[0-9]+' | sort -g | tail -1)" "${t:--}"
  done; echo
done
