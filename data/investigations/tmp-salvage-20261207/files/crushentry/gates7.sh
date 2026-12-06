#!/bin/bash
# gates7.sh: all gates for p-wp7 (final candidate). Progress lines in gates7.progress.
C=$TMPDIR/balloonspace-claude/crushentry; P=$C/p-wp7; G=$C/gates7.progress; rm -f $G
M=$TMPDIR/balloonspace-claude/windowsweep/tools/matrix.sh; T=$TMPDIR/balloonspace-claude/retreatpop/tools
bash $TMPDIR/balloonspace-claude/perf20b/tools/ident-g.sh crushentry-off7 $TMPDIR/balloonspace-claude/mainprobe-frozen/p-b58be3e8 $P > $C/ident-off7.txt 2>&1 &
$M $P $C/ws/edge2.05-on7 "wallpinch=2" BS_WS_MOTION=edge BS_WS_X=2.05 BS_WS_DIR=1 BS_WS_TRAVEL=0.1,0.4,0.9,2.5 > $C/ws/edge2.05-on7.log 2>&1 &
$M $P $C/ws/edge1.2-on7 "wallpinch=2" BS_WS_MOTION=edge BS_WS_X=1.2 BS_WS_DIR=1 BS_WS_TRAVEL=0.1,0.4,0.9,2.5 > $C/ws/edge1.2-on7.log 2>&1 &
wait; echo "wave1 $(date +%H:%M) $(tail -1 $C/ident-off7.txt)" >> $G
$M $P $C/ws/def-on7 "wallpinch=2" > $C/ws/def-on7.log 2>&1 &
$T/matrix.sh $P $C/rpop/base-on7 "wallpinch=2" > $C/rpop/base-on7.log 2>&1 &
wait; echo "wave2 $(date +%H:%M)" >> $G
$T/matrix.sh $P $C/rpop/slow-on7 "wallpinch=2" BS_RP_MOTION=cover,snap,push,squeeze2,lid BS_RP_LEAVE=0.003 > $C/rpop/slow-on7.log 2>&1 &
PROBE=$P bash $TMPDIR/balloonspace-claude/emptynotch/bin/feelknobs.sh "" "wallpinch=2" > $C/feel7.txt 2>&1 &
rm -rf $C/vs7-off $C/vs7-on
bash $TMPDIR/balloonspace-claude/scratch-AK/vscore.sh $P $C/vs7-off "" > $C/vs7-off.log 2>&1 &
bash $TMPDIR/balloonspace-claude/scratch-AK/vscore.sh $P $C/vs7-on "wallpinch=2" > $C/vs7-on.log 2>&1 &
wait
rm -rf $C/vs7-off/ol $C/vs7-on/ol $C/vs7-off/g* $C/vs7-on/g*
python3 $TMPDIR/balloonspace-claude/emptynotch/bin/vcmp.py off:$C/vs7-off/vsp on:$C/vs7-on/vsp > $C/vs7-vcmp.txt 2>&1
for d in base-on7 slow-on7 slow-off; do python3 $T/summ.py $C/rpop/$d > $C/rpop/$d.summ.txt 2>&1; done
echo "GATES7DONE $(date +%H:%M)" >> $G
