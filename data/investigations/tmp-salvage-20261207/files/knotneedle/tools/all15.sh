#!/bin/bash
# all15.sh <probe> <outroot> [knobs]: every family x 15 scenarios with outlines, then scan + catalogue.
P=$1; O=$2; K=${3:-}
T=$TMPDIR/balloonspace-claude/knotneedle/tools/visible-spike
mkdir -p $O/ol $O/vsp
run() {
  local g=$1; shift
  env BS_KNOBS="$K" BS_REQJ_SCEN="$*" BS_OUTLINES=$O/ol $P ~/Documents/Dev/BalloonSpace $O/g$g 0.6 0.4 3 0 reqj > $O/log$g.txt 2>&1
  echo "EXIT $?" >> $O/log$g.txt
}
run 1 cycle,neck0,neck100,hsqz,hsqz0 &
run 2 hsqz100,soft0,soft100,inject,injectn &
run 3 injecthold,injectsave,untie,wrest,wrestn &
wait
$T scan $O/ol/*.bsol --csv $O/vsp > $O/scan.txt 2>&1
python3 ~/Documents/Dev/BalloonSpace/scripts/dev/visible-spike/catalogue.py $O/vsp --top 25 > $O/catalogue.txt 2>&1
echo ALLDONE $(date +%H:%M)
