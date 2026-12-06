#!/bin/bash
# gates-e1.sh <newprobe> <tag>: edge (wp2+esc), ident-g off, feel on, default wsweep + rpop on (wp2+esc)
H=$TMPDIR/balloonspace-claude/halfwin; N=$1; T=$2; B=$H/frozen/p-16275c2a
G=~/Documents/Dev/BalloonSpace/data/worktrees/halfwin/scripts/dev/gates
export BS_GATE_TMP=$H/gates VISIBLE_SPIKE=$TMPDIR/balloonspace-gates/tools/visible-spike
P=$H/gates/progress-$T.txt; echo "start $(date +%H:%M)" > $P
$H/runedge.sh $N $T-esc "wallpinch=2,wpescape=1"; echo "edge $(date +%H:%M)" >> $P
$G/ident-g.sh aw-off-$T $B $N > $H/gates/ident-off-$T.txt 2>&1; echo "ident $(tail -1 $H/gates/ident-off-$T.txt) $(date +%H:%M)" >> $P
PROBE=$N $G/feelknobs.sh "" "wallpinch=2,wpescape=1" > $H/gates/feel-$T.txt 2>&1; echo "feel $(date +%H:%M)" >> $P
$G/matrix.sh wsweep $N $H/gates/ws-$T "wallpinch=2,wpescape=1" > $H/gates/ws-$T.log 2>&1; echo "ws $(date +%H:%M)" >> $P
$G/matrix.sh rpop $N $H/gates/rp-$T "wallpinch=2,wpescape=1" > $H/gates/rp-$T.log 2>&1; echo "rp $(date +%H:%M)" >> $P
echo ALLDONE >> $P
