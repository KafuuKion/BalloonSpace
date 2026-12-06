#!/bin/bash
# knobgates.sh: dry gates of area-smoothing knob variants on the tip probe
W=$TMPDIR/balloonspace-claude/waterfix/k8
B=$W/base-probe; G=$W/kg; mkdir -p $G; rm -f $G/progress
R=~/Documents/Dev/BalloonSpace
PROBE=$B bash $TMPDIR/balloonspace-claude/emptynotch/bin/feelknobs.sh "areasmooth=8" "asarc=1" "areasmooth=8,asarc=1" > $G/feel.txt 2>&1
echo feel >> $G/progress
for k in areasmooth=4 areasmooth=8 asarc=1 areasmooth=8,asarc=1; do
  d=$G/heart-$k; rm -rf $d
  ( env BS_KNOBS="$k" $B $R $d 0.6 0.4 3 0.42 heart 2>&1 | grep -E "seam jag|centroid jump" > $d.txt; rm -rf $d ) &
done
wait
echo heart >> $G/progress
for k in areasmooth=8 asarc=1; do
  bash $TMPDIR/balloonspace-claude/emptynotch/bin/runset.sh $B $G/rs-$k "$k" > $G/rs-$k.txt 2>&1
  python3 $TMPDIR/balloonspace-claude/emptynotch/bin/vcmp.py base:$W/gates/rs-base/vsp $k:$G/rs-$k/vsp > $G/vcmp-$k.txt 2>&1
  rm -rf $G/rs-$k/ol
  echo "rs $k" >> $G/progress
done
echo KGDONE >> $G/progress
