#!/bin/bash
# gates9.sh: all gates for p-wp9 (final: smoothed bound). Progress lines in gates9.progress.
C=$TMPDIR/balloonspace-claude/crushentry; P=$C/p-wp9; G=$C/gates9.progress; rm -f $G
M=$TMPDIR/balloonspace-claude/windowsweep/tools/matrix.sh; T=$TMPDIR/balloonspace-claude/retreatpop/tools
bash $TMPDIR/balloonspace-claude/perf20b/tools/ident-g.sh crushentry-off9 $TMPDIR/balloonspace-claude/mainprobe-frozen/p-b58be3e8 $P > $C/ident-off9.txt 2>&1 &
env BS_KNOBS=wallpinch=2 BS_WS_FAMILIES=round,heart,treble,notes BS_WS_MOTION=edge BS_WS_DIR=1 BS_WS_X=2.05 BS_WS_TRAVEL=0.005,0.01,0.02,0.05,0.1,0.2 BS_WS_HEIGHT=full BS_WS_GRAVITY=0,1 \
  $P ~/Documents/Dev/BalloonSpace $C/tr/o-slow9 0.6 0.4 3 0 wsweep > $C/tr/slow-wp9.csv 2> $C/tr/slow-wp9.err &
$M $P $C/ws/def-on9 "wallpinch=2" > $C/ws/def-on9.log 2>&1 &
$T/matrix.sh $P $C/rpop/base-on9 "wallpinch=2" > $C/rpop/base-on9.log 2>&1 &
wait; echo "wave1 $(date +%H:%M) $(tail -1 $C/ident-off9.txt)" >> $G
$T/matrix.sh $P $C/rpop/slow-on9 "wallpinch=2" BS_RP_MOTION=cover,snap,push,squeeze2,lid BS_RP_LEAVE=0.003 > $C/rpop/slow-on9.log 2>&1 &
PROBE=$P bash $TMPDIR/balloonspace-claude/emptynotch/bin/feelknobs.sh "" "wallpinch=2" > $C/feel9.txt 2>&1 &
rm -rf $C/vs9-off $C/vs9-on
bash $TMPDIR/balloonspace-claude/scratch-AK/vscore.sh $P $C/vs9-off "" > $C/vs9-off.log 2>&1 &
bash $TMPDIR/balloonspace-claude/scratch-AK/vscore.sh $P $C/vs9-on "wallpinch=2" > $C/vs9-on.log 2>&1 &
wait
rm -rf $C/vs9-off/ol $C/vs9-on/ol $C/vs9-off/g* $C/vs9-on/g* $C/tr/o-slow9
python3 $TMPDIR/balloonspace-claude/emptynotch/bin/vcmp.py off:$C/vs9-off/vsp on:$C/vs9-on/vsp > $C/vs9-vcmp.txt 2>&1
for d in base-on9 slow-on9; do python3 $T/summ.py $C/rpop/$d > $C/rpop/$d.summ.txt 2>&1; done
echo "GATES9DONE $(date +%H:%M)" >> $G
