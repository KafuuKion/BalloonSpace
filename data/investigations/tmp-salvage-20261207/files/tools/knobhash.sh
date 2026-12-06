#!/bin/bash
# usage: knobhash.sh <knobs> -> per press run: md5 of frames.csv and the seam/overlap summary, with BS_KNOBS=<knobs>
K=$1; P=${PROBE:-$TMPDIR/balloonspace-claude/build/release/sidepress-probe}; O=$TMPDIR/balloonspace-claude/sidepress
for mode in heart gdonut-press; do
  for gap in 0.6 0.75; do
    d=$O/kh-$mode-$gap; rm -rf $d; mkdir -p $d
    env BS_KNOBS="$K" $P ~/Documents/Dev/BalloonSpace $d $gap 0.4 3 0.42 $mode > $d.log 2>&1
    h=$(md5 -q $d/frames.csv)
    s=$(grep -h 'seam jag' $d.log | cut -c1-70)
    echo "$mode $gap [$K] $h $s"
    rm -rf $d $d.log
  done
done
