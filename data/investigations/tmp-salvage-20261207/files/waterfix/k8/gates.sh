#!/bin/bash
# gates.sh: dry gates for the K8 membrane transport bound (base = 66686b04 probe, fix = bound probe)
W=$TMPDIR/balloonspace-claude/waterfix/k8
B=$W/base-probe; N=$W/fix-probe; G=$W/gates; mkdir -p $G; rm -f $G/progress
bash $TMPDIR/balloonspace-claude/perf20b/tools/ident-g.sh k8 $B $N > $G/ident.txt 2>&1
echo "ident done" >> $G/progress
bash $TMPDIR/balloonspace-claude/emptynotch/bin/runset.sh $B $G/rs-base > $G/rs-base.txt 2>&1
bash $TMPDIR/balloonspace-claude/emptynotch/bin/runset.sh $N $G/rs-fix > $G/rs-fix.txt 2>&1
python3 $TMPDIR/balloonspace-claude/emptynotch/bin/vcmp.py base:$G/rs-base/vsp fix:$G/rs-fix/vsp > $G/vcmp.txt 2>&1
echo "runset done" >> $G/progress
PROBE=$B bash $TMPDIR/balloonspace-claude/emptynotch/bin/feelknobs.sh "" > $G/feel-base.txt 2>&1
PROBE=$N bash $TMPDIR/balloonspace-claude/emptynotch/bin/feelknobs.sh "" > $G/feel-fix.txt 2>&1
echo "feel done" >> $G/progress
bash $TMPDIR/balloonspace-claude/perf20b/tools/timing.sh k8 $B $N 3 > $G/timing.txt 2>&1
echo "GATES DONE" >> $G/progress
