#!/bin/bash
# feelknobs.sh <knobs> ...: feel-mode rebound heights, drag lag and landing compression per knob set (all in parallel).
# PROBE=<sidepress-probe> selects the probe. "" is the defaults. The 1.2.2 feel reference on the defaults:
# rebound heights 37.1,18.5,15.6,13.0 mm | drag: lag mean 19.2 max 28.7 mm, overshoot 67.9 mm | height compression 27.9 mm
source "$(dirname "$0")/common.sh"
P=${PROBE:?set PROBE to a sidepress-probe executable}; O=$GATE_TMP/feel/$$
i=0
for K in "$@"; do
  i=$((i+1)); d=$O/fk-$i; rm -rf $d; mkdir -p $d
  ( env BS_KNOBS="$K" "$P" "$R" $d 0.6 0.4 3 0 feel > $d.log 2>&1
    echo "[$K] $(grep -o 'rebound heights [0-9.,]* mm' $d.log | head -1) | $(grep -o 'drag: lag mean [0-9.]* max [0-9.]* mm, overshoot [0-9.]* mm' $d.log | head -1) | $(grep -o 'height compression [0-9.]* mm' $d.log | head -1)"
    rm -rf $d $d.log ) &
done
wait
rmdir "$O" 2>/dev/null; true
