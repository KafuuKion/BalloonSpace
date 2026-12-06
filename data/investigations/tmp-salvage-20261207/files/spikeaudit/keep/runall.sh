#!/bin/bash
# runall.sh <probe> <outroot> [knobs]: every family x scenario in 3 parallel groups, outlines only.
P=$1; O=$2; K=${3:-}
mkdir -p $O/ol
run() {
  local g=$1; shift
  env BS_KNOBS="$K" BS_REQJ_SCEN="$*" BS_OUTLINES=$O/ol $P ~/Documents/Dev/BalloonSpace $O/g$g 0.6 0.4 3 0 reqj > $O/log$g.txt 2>&1
  echo "EXIT $?" >> $O/log$g.txt
}
[ -z "$K" ] && unset K
run 1 cycle,neck0,neck100,hsqz,hsqz0 &
run 2 hsqz100,soft0,soft100,inject,injectn &
run 3 injecthold,injectsave,untie,wrest,wrestn &
wait
echo ALLDONE
