#!/bin/bash
# dry.sh: rigid mouth option: feel, ident (off vs constants; on vs off), L's vscore set base/on + mechA (no timing)
W=$TMPDIR/balloonspace-claude/waterfix/k10; T=$TMPDIR/balloonspace-claude; P=$W/dry.progress; rm -f $P
PROBE=$W/opt-probe bash $T/emptynotch/bin/feelknobs.sh "" "areamouthrigid=1" > $W/feel.txt 2>&1; echo feel >> $P
bash $T/perf20b/tools/ident-g.sh k10rig $W/opt-probe $W/rigid-probe > $W/ident-rigid.txt 2>&1; echo ident >> $P
bash $T/knot3/tools/vscore.sh $W/opt-probe $W/vs-base > $W/vs-base.log 2>&1
bash $T/knot3/tools/vscore.sh $W/opt-probe $W/vs-rigid areamouthrigid=1 > $W/vs-rigid.log 2>&1
rm -rf $W/vs-base/ol $W/vs-rigid/ol
python3 $T/knot3/tools/mechA.py base:$W/vs-base/vsp rigid:$W/vs-rigid/vsp > $W/mechA.txt 2>&1
python3 $T/emptynotch/bin/vcmp.py base:$W/vs-base/vsp rigid:$W/vs-rigid/vsp | tail -1 >> $W/mechA.txt 2>&1
echo DRYDONE >> $P
