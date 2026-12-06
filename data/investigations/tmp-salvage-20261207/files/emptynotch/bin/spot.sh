#!/bin/bash
# spot.sh: wrest + neck100, all families, base build vs new build with the options; outlines + vsp scan
S=$TMPDIR/balloonspace-claude/emptynotch; VS=$TMPDIR/balloonspace-claude/tools/visible-spike
B=$TMPDIR/balloonspace-claude/e-frozen/release/sidepress-probe; N=$S/build/release/sidepress-probe
for v in base wgab; do
  O=$S/spot-$v; rm -rf "${O:?}"; mkdir -p $O/ol $O/vsp
  if [ $v = base ]; then P=$B; K=""; else P=$N; K="wallgap=2.5,areabridge=1"; fi
  ( env BS_KNOBS="$K" BS_REQJ_SCEN=wrest,neck100 BS_OUTLINES=$O/ol $P ~/Documents/Dev/BalloonSpace $O/out 0.6 0.4 3 0 reqj > $O/log.txt 2>&1; echo "EXIT $?" >> $O/log.txt ) &
done
wait
for v in base wgab; do $VS scan $S/spot-$v/ol/*.bsol --csv $S/spot-$v/vsp > $S/spot-$v/scan.txt 2>&1 & done
wait
python3 $S/bin/vcmp.py base:$S/spot-base/vsp wgab:$S/spot-wgab/vsp
