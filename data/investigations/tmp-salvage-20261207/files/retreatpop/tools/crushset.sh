#!/bin/bash
# crushset.sh <probe> <tag> <knobs>: squeeze slider 100 (crush and covered paths), hold 240, slow leave
RP=$TMPDIR/balloonspace-claude/retreatpop
$RP/tools/matrix.sh $1 $RP/m-crush-$2 "$3" BS_RP_MOTION=cover,push,squeeze2,lid BS_RP_LEAVE=0.003 BS_RP_SQUEEZEOFF=1 BS_RP_HOLD=240
