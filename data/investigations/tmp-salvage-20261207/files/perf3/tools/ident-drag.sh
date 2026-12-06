#!/bin/bash
# ident-drag.sh <label> <baseProbe> <newProbe> : drag20 and drag8 (3 s settle, 20 s drag) BS_HASH per-frame vertex hashes, base vs new
# (the checkpoint hash is not compared: it differs between two runs of the same binary)
L=$1; B=$2; N=$3
R=~/Documents/Dev/BalloonSpace
D=$TMPDIR/balloonspace-claude/perf3/ident/$L-drag
rm -rf "${D:?}"; mkdir -p "$D"
for v in base new; do
  P=$B; [ $v = new ] && P=$N
  for m in drag20 drag8; do
    ( env BS_HASH=1 BS_DRAG_SETTLE=3 "$P" $R "$D/$m-$v" 0.6 0.4 3 0 $m 2>&1 | grep "trace hash" > "$D/$m-$v.out" ) &
  done
done
wait
ok=1
for m in drag20 drag8; do
  b=$(grep -o "[0-9]* frames vertices [0-9a-f]*" "$D/$m-base.out"); n=$(grep -o "[0-9]* frames vertices [0-9a-f]*" "$D/$m-new.out")
  if [ -n "$b" ] && [ "$b" = "$n" ]; then echo "$m OK $n"; else echo "$m DIFF base[$b] new[$n]"; ok=0; fi
done
[ $ok = 1 ] && echo "DRAG IDENTICAL" || echo "DRAG DIFFERENT"
