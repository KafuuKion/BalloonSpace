#!/bin/bash
C=$TMPDIR/balloonspace-claude/crushentry; P=$C/p-wp6; M=$TMPDIR/balloonspace-claude/windowsweep/tools/matrix.sh; T=$TMPDIR/balloonspace-claude/retreatpop/tools
BS_WS_FAMILIES="round bunny rabbit-cookie treble heart" $M $P $C/ws/corner-rest "" BS_WS_MOTION=snap BS_WS_X=2.25 BS_WS_DIR=-1 BS_WS_TRAVEL=0.001 BS_WS_HEIGHT=full BS_WS_GRAVITY=1 > $C/ws/corner-rest.log 2>&1 &
$M $P $C/ws/edge2.05-on6 "wallpinch=2" BS_WS_MOTION=edge BS_WS_X=2.05 BS_WS_DIR=1 BS_WS_TRAVEL=0.1,0.4,0.9,2.5 > $C/ws/edge2.05-on6.log 2>&1 &
$M $P $C/ws/edge1.2-on6 "wallpinch=2" BS_WS_MOTION=edge BS_WS_X=1.2 BS_WS_DIR=1 BS_WS_TRAVEL=0.1,0.4,0.9,2.5 > $C/ws/edge1.2-on6.log 2>&1 &
wait
$M $P $C/ws/def-on6 "wallpinch=2" > $C/ws/def-on6.log 2>&1 &
$T/matrix.sh $P $C/rpop/base-on6 "wallpinch=2" > $C/rpop/base-on6.log 2>&1 &
wait
python3 $T/summ.py $C/rpop/base-on6 > $C/rpop/base-on6.summ.txt 2>&1
echo WS6DONE $(date +%H:%M)
