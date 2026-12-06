#!/bin/bash
# usage: feelknobs.sh <knobs> ... -> feel-mode rebound heights and drag lag per knob set (all in parallel)
P=${PROBE:-$TMPDIR/balloonspace-claude/build/release/sidepress-probe}; O=/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/emptynotch/feel
i=0
for K in "$@"; do
  i=$((i+1)); d=$O/fk-$i; rm -rf $d; mkdir -p $d
  ( env BS_KNOBS="$K" $P ~/Documents/Dev/BalloonSpace $d 0.6 0.4 3 0 feel > $d.log 2>&1
    echo "[$K] $(grep -o 'rebound heights [0-9.,]* mm' $d.log | head -1) | $(grep -o 'drag: lag mean [0-9.]* max [0-9.]* mm, overshoot [0-9.]* mm' $d.log | head -1) | $(grep -o 'height compression [0-9.]* mm' $d.log | head -1)"
    rm -rf $d $d.log ) &
done
wait
