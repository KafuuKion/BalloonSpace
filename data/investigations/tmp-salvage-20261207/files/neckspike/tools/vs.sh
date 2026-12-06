#!/bin/bash
# vs.sh <probe> <outroot> [knobs]: same scenarios as scripts/dev/gates/vscore.sh, but the scan runs one
# visible-spike process per outline file (5 at a time) and the outline dumps are deleted after scanning.
N=$TMPDIR/balloonspace-claude/neckspike
R=~/Documents/Dev/BalloonSpace/data/worktrees/neckspike
VS=$N/gates/tools/visible-spike
P=$1; O=$2; K=${3:-}
rm -rf "$O"; mkdir -p $O/ol $O/vsp
run() {
  local g=$1; shift
  env BS_KNOBS="$K" BS_REQJ_SCEN="$*" BS_OUTLINES=$O/ol "$P" "$R" $O/g$g 0.6 0.4 3 0 reqj > $O/log$g.txt 2>&1
  echo "EXIT $?" >> $O/log$g.txt
}
run 1 cycle,neck0 &
run 2 neck100,hsqz,soft100 &
run 3 wrest,wrestn &
wait
i=0; for b in $O/ol/*.bsol; do "$VS" scan $b --csv $O/vsp > $b.scan 2>&1 & i=$((i+1)); [ $((i % 6)) -eq 0 ] && wait; done; wait
cat $O/ol/*.scan > $O/scan.txt
python3 "$R/scripts/dev/visible-spike/catalogue.py" $O/vsp --top 25 > $O/catalogue.txt 2>&1
python3 $N/tools/mechA.py x:$O/vsp > $O/mechA.txt 2>&1
[ -n "${KEEP_OL:-}" ] || rm -rf $O/ol
echo ALLDONE $(date +%H:%M)
