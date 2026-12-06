#!/bin/bash
# slowset.sh <probe> <tag> <knobs>: slow-leave map (windows leave at 0.003 m per frame)
RP=$TMPDIR/balloonspace-claude/retreatpop
$RP/tools/matrix.sh $1 $RP/m-slow-$2 "$3" BS_RP_MOTION=cover,snap,push,squeeze2,lid BS_RP_LEAVE=0.003
