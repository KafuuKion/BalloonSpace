#!/bin/bash
# final-dry.sh: clean probe: ident off (constants) / on, feel on, H runset base(off)/on + vcmp, vscore on = roots in (default form) (no timing)
K=$TMPDIR/balloonspace-claude/waterfix/k10; T=$TMPDIR/balloonspace-claude; P=$K/final-dry.progress; rm -f $P
bash $T/perf20b/tools/ident-g.sh k10off $K/final-probe $K/final-probe > $K/fident-off.txt 2>&1
bash $T/perf20b/tools/ident-g.sh k10on $K/final-probe $K/finalon-probe > $K/fident-on.txt 2>&1; echo ident >> $P
PROBE=$K/final-probe bash $T/emptynotch/bin/feelknobs.sh "areamouthrigid=1" > $K/ffeel.txt 2>&1; echo feel >> $P
bash $T/emptynotch/bin/runset.sh $K/final-probe $K/rs-off > $K/rs-off.txt 2>&1
bash $T/emptynotch/bin/runset.sh $K/final-probe $K/rs-on areamouthrigid=1 > $K/rs-on.txt 2>&1
python3 $T/emptynotch/bin/vcmp.py off:$K/rs-off/vsp on:$K/rs-on/vsp > $K/rs-vcmp.txt 2>&1
(cd $K/rs-off/ol && find . -type f | sort | xargs md5 -r | md5) > $K/rs-off.md5
rm -rf "${K:?}"/rs-off/ol "${K:?}"/rs-on/ol; echo runset >> $P
bash $T/knot3/tools/vscore.sh $K/final-probe $K/vs-final areamouthrigid=1 > $K/vs-final.log 2>&1; rm -rf "${K:?}"/vs-final/ol
python3 $T/knot3/tools/mechA.py base:$K/vs-base/vsp final:$K/vs-final/vsp rigid:$K/vs-rigid/vsp noroots:$K/vs-noroots/vsp > $K/fmechA.txt 2>&1
echo FDRYDONE >> $P
