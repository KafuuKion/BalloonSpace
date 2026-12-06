#!/bin/bash
# gates.sh: final gates for thread S (default identity, feel, spikes) + final wsweep matrices. Progress in gates.progress.
W=$TMPDIR/balloonspace-claude/windowsweep; T=$TMPDIR/balloonspace-claude; P=$W/gates.progress; rm -f $P
B=$T/mainprobe-frozen/p-027b2930; N=$W/p-final
bash $T/perf20b/tools/ident-g.sh wsweepS $B $N > $W/ident.txt 2>&1; echo "ident $(tail -1 $W/ident.txt)" >> $P
PROBE=$N bash $T/emptynotch/bin/feelknobs.sh "" "wsweepbo=1" "wsweep=2,wsweepk=0.5" > $W/feel.txt 2>&1; echo feel >> $P
rm -rf $W/rs-base $W/rs-new; bash $T/emptynotch/bin/runset.sh $B $W/rs-base > $W/rs-base.log 2>&1 & bash $T/emptynotch/bin/runset.sh $N $W/rs-new > $W/rs-new.log 2>&1 & wait
rm -rf $W/rs-base/ol $W/rs-new/ol; python3 $T/emptynotch/bin/vcmp.py base:$W/rs-base/vsp new:$W/rs-new/vsp > $W/rs-vcmp.txt 2>&1; echo runset >> $P
rm -rf $W/vs-base $W/vs-new; bash $T/knot3/tools/vscore.sh $B $W/vs-base > $W/vs-base.log 2>&1 & bash $T/knot3/tools/vscore.sh $N $W/vs-new > $W/vs-new.log 2>&1 & wait
rm -rf $W/vs-base/ol $W/vs-new/ol; python3 $T/emptynotch/bin/vcmp.py base:$W/vs-base/vsp new:$W/vs-new/vsp > $W/vs-vcmp.txt 2>&1; echo vscore >> $P
$W/tools/matrix.sh $N $W/m-final "" > $W/m-final.log 2>&1; echo m-final >> $P
$W/tools/matrix.sh $N $W/m-final-bo "wsweepbo=1" > $W/m-final-bo.log 2>&1; echo m-final-bo >> $P
echo GATESDONE >> $P
