#!/bin/bash
# baseset.sh <probe> <tag> <knobs>: base map (all motions, windows leave at 0.02 m per frame)
RP=$TMPDIR/balloonspace-claude/retreatpop
$RP/tools/matrix.sh $1 $RP/m-base-$2 "$3"
