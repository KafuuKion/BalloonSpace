#!/bin/bash
# runset.sh <probe> <outroot> [knobs]: 7 families x gate scenarios, 3 parallel groups, outlines + vsp scan
P=$1; O=$2; K=${3:-}
VS=$TMPDIR/balloonspace-claude/tools/visible-spike
mkdir -p $O/ol $O/vsp
run() {
  local g=$1; shift
  env BS_KNOBS="$K" BS_REQJ_SCEN="$*" BS_OUTLINES=$O/ol $P ~/Documents/Dev/BalloonSpace $O/g$g 0.6 0.4 3 0 reqj > $O/log$g.txt 2>&1
  echo "EXIT $?" >> $O/log$g.txt
}
run 1 cycle &
run 2 soft100,inject &
run 3 injecthold,injectn,injectsave &
wait
$VS scan $O/ol/*.bsol --csv $O/vsp > $O/scan.txt 2>&1
echo ALLDONE
