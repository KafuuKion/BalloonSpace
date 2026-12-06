#!/bin/bash
# wsruns.sh: wsweep default matrix (flick/snap/cover, 840 cases) and edge matrix with spike scans, off vs wallpinch=2.
C=$TMPDIR/balloonspace-claude/crushentry; P=$C/p-wp4; M=$TMPDIR/balloonspace-claude/windowsweep/tools/matrix.sh
$M $P $C/ws/def-off "" > $C/ws/def-off.log 2>&1 &
$M $P $C/ws/def-on "wallpinch=2" > $C/ws/def-on.log 2>&1 &
wait
for x in 2.05 1.2; do
  $M $P $C/ws/edge$x-off "" BS_WS_MOTION=edge BS_WS_X=$x BS_WS_DIR=1 BS_WS_TRAVEL=0.1,0.4,0.9,2.5 > $C/ws/edge$x-off.log 2>&1 &
  $M $P $C/ws/edge$x-on "wallpinch=2" BS_WS_MOTION=edge BS_WS_X=$x BS_WS_DIR=1 BS_WS_TRAVEL=0.1,0.4,0.9,2.5 > $C/ws/edge$x-on.log 2>&1 &
  wait
done
echo WSDONE $(date +%H:%M)
