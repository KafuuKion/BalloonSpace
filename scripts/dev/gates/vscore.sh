#!/bin/bash
# vscore.sh <probe> <outroot> [knobs]: spike census. The top spike scenarios (reqj cycle, neck0, neck100, hsqz,
# soft100, wrest, wrestn) for all 7 families with outlines dumped, then the visible-spike scan and catalogue.
# Compare two censuses with vcmp.py off:<outA>/vsp on:<outB>/vsp. The outline dumps (<outroot>/ol) are large;
# delete them once scanned.
source "$(dirname "$0")/common.sh"
P=$1; O=$2; K=${3:-}
need_vs || exit 1
mkdir -p $O/ol $O/vsp
run() {
  local g=$1; shift
  env BS_KNOBS="$K" BS_REQJ_SCEN="$*" BS_OUTLINES=$O/ol "$P" "$R" $O/g$g 0.6 0.4 3 0 reqj > $O/log$g.txt 2>&1
  echo "EXIT $?" >> $O/log$g.txt
}
run 1 cycle,neck0 &
run 2 neck100,hsqz,soft100 &
run 3 wrest,wrestn &
wait
"$VS" scan $O/ol/*.bsol --csv $O/vsp > $O/scan.txt 2>&1
python3 "$R/scripts/dev/visible-spike/catalogue.py" $O/vsp --top 25 > $O/catalogue.txt 2>&1
echo ALLDONE $(date +%H:%M)
