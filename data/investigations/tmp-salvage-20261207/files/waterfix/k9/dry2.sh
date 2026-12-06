#!/bin/bash
# dry2.sh: gap-gated clip: ident off/on, heart seam, runset+vcmp on (no timing: deferred)
W=$TMPDIR/balloonspace-claude/waterfix/k9; T=$TMPDIR/balloonspace-claude
B=$TMPDIR/balloonspace-claude/waterfix/k8/base-probe; G=$W/gates2; mkdir -p $G; P=$G/progress; rm -f $P
bash $T/perf20b/tools/ident-g.sh k9goff $B $W/gap-probe > $G/ident-off.txt 2>&1; echo "ident off" >> $P
bash $T/perf20b/tools/ident-g.sh k9gon $B $W/gapon-probe > $G/ident-on.txt 2>&1; echo "ident on" >> $P
grep -E "seam jag|centroid jump" $T/perf20b/ident/k9gon/heart-base.out $T/perf20b/ident/k9gon/heart-new.out > $G/heart.txt 2>&1
bash $T/emptynotch/bin/runset.sh $W/gap-probe $G/rs-on areafoldclip=1 > $G/rs-on.txt 2>&1
python3 $T/emptynotch/bin/vcmp.py base:$TMPDIR/balloonspace-claude/waterfix/k8/gates/rs-base/vsp on:$G/rs-on/vsp > $G/vcmp-on.txt 2>&1
grep -h "^\[k9\]" $G/rs-on/log*.txt > $G/rs-fires.txt 2>&1
echo DRYDONE >> $P
