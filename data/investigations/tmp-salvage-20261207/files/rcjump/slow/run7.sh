#!/bin/bash
# usage: run.sh <probe> <tag> <knobs>   -> slow/<tag>.csv (48 cases), slow/ol-<tag>/*.bsol, slow/vsp-<tag>/, slow/scan-<tag>.txt
P=$1; TAG=$2; KN=$3; R=$TMPDIR/balloonspace-claude/rcjump; REPO=~/Documents/Dev/BalloonSpace/data/worktrees/rcjump
VS=$R/gates/tools/visible-spike; D=$R/slow
for fam in ${FAMS:-round heart treble notes}; do
  ( env BS_KNOBS="$KN" BS_WS_FAMILIES=$fam BS_WS_MOTION=edge BS_WS_DIR=1 BS_WS_X=2.05 BS_WS_TRAVEL=0.005,0.01,0.02,0.05,0.1,0.2 BS_WS_HEIGHT=full BS_WS_GRAVITY=0,1 \
      BS_OUTLINES=$D/ol-$TAG $P $REPO $D/o-$TAG-$fam 0.6 0.4 3 0 wsweep > $D/$TAG-$fam.csv 2> $D/$TAG-$fam.err; rm -rf $D/o-$TAG-$fam ) &
done
wait
{ head -2 $D/$TAG-round.csv; for fam in ${FAMS:-round heart treble notes}; do tail -n +3 $D/$TAG-$fam.csv; done; } > $D/$TAG.csv
mkdir -p $D/vsp-$TAG; $VS scan $D/ol-$TAG/*.bsol --csv $D/vsp-$TAG > $D/scan-$TAG.txt 2>&1
echo "DONE $TAG $(date +%H:%M)" >> $D/progress
