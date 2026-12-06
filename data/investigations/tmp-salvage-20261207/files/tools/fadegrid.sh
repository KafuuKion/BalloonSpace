#!/bin/bash
# usage: fadegrid.sh [families] -> fillscan + phasesum for the junction fade width (fadefrac) without the Notes-only relax.
FAM=${1:-notes}
T=$TMPDIR/balloonspace-claude/tools
for spec in "fg-base:" "fg-nr:nonotesrelax=1" "fg-f025:nonotesrelax=1,fadefrac=0.25" "fg-f05:nonotesrelax=1,fadefrac=0.5" "fg-f1:nonotesrelax=1,fadefrac=1"; do
  L=${spec%%:*}; K=${spec#*:}
  bash $T/fillscan.sh $L "$K" $FAM
  python3 $T/phasesum.py $L $FAM
done
