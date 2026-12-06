#!/bin/bash
# wait8.sh: when build8 finishes, freeze p-wp10 and run the edge matrices with spikes.
C=$TMPDIR/balloonspace-claude/crushentry
until grep -qE "Build complete|error:" $C/build8.log; do sleep 5; done
grep -q "Build complete" $C/build8.log || { echo BUILD10FAIL; exit 1; }
cp $C/build8/release/sidepress-probe $C/p-wp10
M=$TMPDIR/balloonspace-claude/windowsweep/tools/matrix.sh
$M $C/p-wp10 $C/ws/edge2.05-on10 "wallpinch=2" BS_WS_MOTION=edge BS_WS_X=2.05 BS_WS_DIR=1 BS_WS_TRAVEL=0.1,0.4,0.9,2.5 > $C/ws/edge2.05-on10.log 2>&1 &
$M $C/p-wp10 $C/ws/edge1.2-on10 "wallpinch=2" BS_WS_MOTION=edge BS_WS_X=1.2 BS_WS_DIR=1 BS_WS_TRAVEL=0.1,0.4,0.9,2.5 > $C/ws/edge1.2-on10.log 2>&1 &
wait; echo EDGE10DONE
