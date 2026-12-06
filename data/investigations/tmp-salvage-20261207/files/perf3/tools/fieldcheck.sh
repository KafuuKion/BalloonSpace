#!/bin/bash
# fieldcheck.sh <probe> : snapshot lambda/optical field hashes, parallel fields (default) vs serial (parbody=0)
P=$1; R=~/Documents/Dev/BalloonSpace
D=$TMPDIR/balloonspace-claude/perf3/ident/fieldcheck; rm -rf "${D:?}"; mkdir -p $D
for m in many20 many10 drag20; do
  ( env BS_HASH=1 BS_DRAG_SETTLE=3 "$P" $R $D/$m-par 0.6 0.4 3 0 $m 2>&1 | grep "hash" > $D/$m-par.out ) &
  ( env BS_HASH=1 BS_DRAG_SETTLE=3 BS_KNOBS=parbody=0 "$P" $R $D/$m-ser 0.6 0.4 3 0 $m 2>&1 | grep "hash" > $D/$m-ser.out ) &
done
wait
ok=1
for m in many20 many10 drag20; do
  a=$(grep -o "frames vertices [0-9a-f]*\|field hash: [0-9a-f]*" $D/$m-par.out | tr '\n' ' '); b=$(grep -o "frames vertices [0-9a-f]*\|field hash: [0-9a-f]*" $D/$m-ser.out | tr '\n' ' ')
  if [ -n "$a" ] && [ "$a" = "$b" ]; then echo "$m OK $a"; else echo "$m DIFF par[$a] ser[$b]"; ok=0; fi
done
[ $ok = 1 ] && echo "FIELDS IDENTICAL" || echo "FIELDS DIFFERENT"
