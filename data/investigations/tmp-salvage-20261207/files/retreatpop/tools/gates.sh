#!/bin/bash
# gates.sh: thread U gates. Progress in gates.progress. No timing (load too high).
W=$TMPDIR/balloonspace-claude/retreatpop; T=$TMPDIR/balloonspace-claude; P=$W/gates.progress; rm -f $P
B=$T/mainprobe-frozen/p-63b273ff; N=$W/frozen/p-final; NO=$W/frozen/p-final-rext
bash $T/perf20b/tools/ident-g.sh retreatpopU $B $N > $W/ident.txt 2>&1; echo "ident $(tail -1 $W/ident.txt)" >> $P
bash $T/perf20b/tools/ident-g.sh retreatpopUon $N $NO > $W/ident-on.txt 2>&1; echo "ident-on $(tail -1 $W/ident-on.txt)" >> $P
PROBE=$N bash $T/emptynotch/bin/feelknobs.sh "" "rext=1" "rcut=0.5" > $W/feel.txt 2>&1; echo feel >> $P
rm -rf $W/rs-off $W/rs-on; bash $T/emptynotch/bin/runset.sh $N $W/rs-off > $W/rs-off.log 2>&1 & bash $T/emptynotch/bin/runset.sh $N $W/rs-on rext=1 > $W/rs-on.log 2>&1 & wait
rm -rf $W/rs-off/ol $W/rs-on/ol $W/rs-off/g* $W/rs-on/g*; python3 $T/emptynotch/bin/vcmp.py off:$W/rs-off/vsp on:$W/rs-on/vsp > $W/rs-vcmp.txt 2>&1; echo runset >> $P
rm -rf $W/vs-off $W/vs-on; bash $T/knot3/tools/vscore.sh $N $W/vs-off > $W/vs-off.log 2>&1 & bash $T/knot3/tools/vscore.sh $N $W/vs-on rext=1 > $W/vs-on.log 2>&1 & wait
rm -rf $W/vs-off/ol $W/vs-on/ol $W/vs-off/g* $W/vs-on/g*; python3 $T/emptynotch/bin/vcmp.py off:$W/vs-off/vsp on:$W/vs-on/vsp > $W/vs-vcmp.txt 2>&1; echo vscore >> $P
$T/windowsweep/tools/matrix.sh $N $W/ws-off "" > $W/ws-off.log 2>&1; echo ws-off >> $P
$T/windowsweep/tools/matrix.sh $N $W/ws-on "rext=1" > $W/ws-on.log 2>&1; echo ws-on >> $P
echo GATESDONE >> $P
