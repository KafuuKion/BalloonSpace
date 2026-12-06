#!/bin/bash
# dry.sh: ident off/on, runset+vcmp on, feel on, heart seam on, timing on (base = 66686b04 probe, same sources as 9e7c7a3a)
W=$TMPDIR/balloonspace-claude/waterfix/k9; T=$TMPDIR/balloonspace-claude
B=$TMPDIR/balloonspace-claude/waterfix/k8/base-probe; G=$W/gates; mkdir -p $G; P=$G/progress; rm -f $P
bash $T/perf20b/tools/ident-g.sh k9off $B $W/clip-probe > $G/ident-off.txt 2>&1; echo "ident off" >> $P
bash $T/perf20b/tools/ident-g.sh k9on $B $W/clipon-probe > $G/ident-on.txt 2>&1; echo "ident on" >> $P
grep -E "seam jag|centroid jump" $T/perf20b/ident/k9on/heart-base.out $T/perf20b/ident/k9on/heart-new.out > $G/heart.txt 2>&1
PROBE=$W/clip-probe bash $T/emptynotch/bin/feelknobs.sh "areafoldclip=1" "areafoldclip=1,areafoldtransport=1" > $G/feel.txt 2>&1; echo feel >> $P
bash $T/emptynotch/bin/runset.sh $W/clip-probe $G/rs-on areafoldclip=1 > $G/rs-on.txt 2>&1
python3 $T/emptynotch/bin/vcmp.py base:$TMPDIR/balloonspace-claude/waterfix/k8/gates/rs-base/vsp on:$G/rs-on/vsp > $G/vcmp-on.txt 2>&1
rm -rf $G/rs-on/ol; echo "runset on" >> $P
echo DRYDONE >> $P
