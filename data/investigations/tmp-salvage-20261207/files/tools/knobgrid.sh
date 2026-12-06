#!/bin/bash
# usage: knobgrid.sh <families> <label:knobs> ... -> fillscan + phasesum per spec (labels short, knobs comma-separated)
FAM=$1; shift
T=$TMPDIR/balloonspace-claude/tools
for spec in "$@"; do
  L=${spec%%:*}; K=${spec#*:}
  bash $T/fillscan.sh $L "$K" $FAM
  python3 $T/phasesum.py $L $FAM
done
