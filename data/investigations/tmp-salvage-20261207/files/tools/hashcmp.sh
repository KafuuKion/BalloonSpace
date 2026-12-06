#!/bin/bash
# usage: hashcmp.sh <label> <args...>  -> runs base and new probe with BS_HASH=1, compares non-timing output
L=$1; shift
for v in base new; do
  if [ $v = base ]; then P=${BASEP:-$TMPDIR/balloonspace-claude/perf-baseline/bin/sidepress-probe}; else P=$TMPDIR/balloonspace-claude/build/release/sidepress-probe; fi
  d=$TMPDIR/balloonspace-claude/sidepress/hc-$L-$v; rm -rf $d; mkdir -p $d
  env BS_HASH=1 $P ~/Documents/Dev/BalloonSpace $d "$@" 2>&1 | grep -v "ms\b\|us\b\| ms \|time\|elapsed\|cost" > $d.out
done
if cmp -s $TMPDIR/balloonspace-claude/sidepress/hc-$L-base.out $TMPDIR/balloonspace-claude/sidepress/hc-$L-new.out; then echo "$L identical ($(wc -l < $TMPDIR/balloonspace-claude/sidepress/hc-$L-new.out) lines, $(grep -ci hash $TMPDIR/balloonspace-claude/sidepress/hc-$L-new.out) hash lines)"; else echo "$L DIFFERS"; diff $TMPDIR/balloonspace-claude/sidepress/hc-$L-base.out $TMPDIR/balloonspace-claude/sidepress/hc-$L-new.out | head -5; fi
