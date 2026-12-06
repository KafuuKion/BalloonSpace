#!/bin/bash
# gates.sh: dry gates for the K7 bound (base = dea3b802 probe, fix = bound probe)
W=$TMPDIR/balloonspace-claude/waterfix/k7
B=$W/base-probe; N=$W/fix2-probe; G=$W/gates2; mkdir -p $G
bash $TMPDIR/balloonspace-claude/perf20b/tools/ident-g.sh k7blend $B $N > $G/ident.txt 2>&1
echo "ident done" > $G/progress
bash $TMPDIR/balloonspace-claude/emptynotch/bin/runset.sh $N $G/rs-fix > $G/rs-fix.txt 2>&1
python3 $TMPDIR/balloonspace-claude/emptynotch/bin/vcmp.py base:$W/gates/rs-base/vsp fix:$G/rs-fix/vsp > $G/vcmp.txt 2>&1
echo "runset done" >> $G/progress
PROBE=$N bash $TMPDIR/balloonspace-claude/emptynotch/bin/feelknobs.sh "" > $G/feel-fix.txt 2>&1
echo "feel done" >> $G/progress
bash $TMPDIR/balloonspace-claude/perf20b/tools/timing.sh k7blend $B $N 3 > $G/timing.txt 2>&1
echo "GATES DONE" >> $G/progress
