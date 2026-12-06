#!/bin/bash
# stopset.sh <probe> <tag> <knobs>: stop map (coverstop, pushstop, squeeze2stop, lidstop at 0.7/0.5/0.35/0.2)
RP=$TMPDIR/balloonspace-claude/retreatpop
$RP/tools/matrix.sh $1 $RP/m-stop-$2 "$3" BS_RP_MOTION=coverstop,pushstop,squeeze2stop,lidstop BS_RP_D_cover=0.4 BS_RP_D_push=0.02 BS_RP_D_squeeze2=0.02 BS_RP_D_lid=0.02 BS_RP_STOP=0.7,0.5,0.35,0.2 BS_RP_HOLD=60 BS_RP_AFTER=150
