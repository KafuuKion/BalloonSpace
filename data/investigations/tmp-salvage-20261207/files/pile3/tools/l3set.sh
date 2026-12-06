#!/bin/bash
# usage: l3set.sh <probe> <outroot> <label=knobs> ...  -> l3crowd air and helium per knob set
B=$1; O=$2; shift 2; R=~/Documents/Dev/BalloonSpace
for spec in "$@"; do L=${spec%%=*}; K=${spec#*=}; [ "$K" = "-" ] && K=""
  for g in air helium; do d=$O/$L-$g; mkdir -p $d
    ( env BS_KNOBS=$K BS_L3_GAS=$g $B $R $d 0.6 0.4 3 0 l3crowd > $d/log.txt 2>&1 ) &
  done
done
wait
for spec in "$@"; do L=${spec%%=*}
  for g in air helium; do f=$O/$L-$g/log.txt; echo "== $L $g"; grep -E "^l3crowd|last 2 s|at end" $f | sed -E 's/^l3crowd [a-z]+ //' | cut -c1-260; done
done
