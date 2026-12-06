#!/bin/bash
# cost.sh <rounds>: many3 physics CPU ms/frame, base / new off / new wallgap+areabridge, interleaved, one at a time
S=$TMPDIR/balloonspace-claude/emptynotch; B=$TMPDIR/balloonspace-claude/e-frozen/release/sidepress-probe; N=$S/build/release/sidepress-probe
O=$S/cost; mkdir -p $O
for r in $(seq 1 ${1:-2}); do
  for v in base off on; do
    case $v in base) P=$B; K="";; off) P=$N; K="";; on) P=$N; K="wallgap=2.5,areabridge=1";; esac
    rm -rf "${O:?}/m-$v"
    env BS_KNOBS="$K" $P ~/Documents/Dev/BalloonSpace $O/m-$v 0.6 0.4 3 0 many3 > $O/m-$v.log 2>&1
    echo "$r $v $(grep -o 'physics CPU [0-9.]* ms/frame mean[^,;|]*\|physics CPU mean [0-9.]*\|CPU [0-9.]* ms/frame mean, [0-9.]* max' $O/m-$v.log | head -1)"
  done
done
