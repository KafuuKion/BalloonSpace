#!/bin/bash
# usage: run-set.sh <probe> <outdir> [press|other|all]   (BS_KNOBS passed through)
B=$1; O=$2; WHAT=${3:-all}; R=~/Documents/Dev/BalloonSpace
mkdir -p $O
run() { local d=$O/$1; shift; mkdir -p $d; "$@" > $d/log.txt 2>&1; echo "EXIT $?" >> $d/log.txt; }
pressA() { for g in 0.85 0.75 0.6 0.55; do run press-heart-$g env $B $R $O/press-heart-$g $g 0.4 3 0.42 heart; done; }
pressB() { for g in 0.85 0.75 0.6 0.55; do run press-gd-$g env $B $R $O/press-gd-$g $g 0.4 3 0.42 gdonut-press; done; }
pressC() { for s in bunny notes rabbit-cookie treble; do run press-$s-0.6 env BS_PRESS_SHAPE=$s $B $R $O/press-$s-0.6 0.6 0.4 3 0.42 heart; done; }
otherA() { for m in commands sleepwake l3crowd many3; do run $m env $B $R $O/$m 0.6 0.4 3 0 $m; done; run feel env $B $R $O/feel 0.6 0.4 3 0 feel; }
pileA() { for L in "$@"; do run pile-L$L env BS_DRAG_LAYOUT=$L BS_DRAG_SETTLE=60 BS_DRAG_SKIP=1 $B $R $O/pile-L$L 0.6 0.4 3 0 drag10; done; }
case $WHAT in
 press) pressA & pressB & pressC & wait ;;
 other) otherA & pileA 0 1 2 & pileA 3 4 5 & wait ;;
 all) pressA & pressB & pressC & otherA & pileA 0 1 2 & pileA 3 4 5 & wait ;;
esac
echo ALLDONE > $O/DONE-$WHAT
