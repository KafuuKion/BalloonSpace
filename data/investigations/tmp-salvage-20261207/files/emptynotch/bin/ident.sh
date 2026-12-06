#!/bin/bash
# ident.sh <baseProbe> <newProbe> -> option-off identity: many3 hash and heart side press outputs
B=$1; N=$2; D=/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T//balloonspace-claude/emptynotch/ident; rm -rf $D; mkdir -p $D
for v in base new; do
  if [ $v = base ]; then P=$B; else P=$N; fi
  ( env BS_HASH=1 $P ~/Documents/Dev/BalloonSpace $D/m-$v 0.6 0.4 3 0 many3 2>&1 | grep -v "ms\b\|us\b\| ms \|time\|elapsed\|cost" > $D/m-$v.out ) &
  ( $P ~/Documents/Dev/BalloonSpace $D/h-$v 0.6 0.4 3 0.42 heart 2>&1 | grep -v "ms\b\|us\b\| ms \|time\|elapsed\|cost" > $D/h-$v.out ) &
  wait
done
wait
echo "many3 vertices: $(grep -i 'vertices' $D/m-base.out | head -2 | tr '\n' ' ') || $(grep -i 'vertices' $D/m-new.out | head -2 | tr '\n' ' ')"
if cmp -s <(grep -iv checkpoint $D/m-base.out) <(grep -iv checkpoint $D/m-new.out); then echo "many3 identical ($(wc -l < $D/m-new.out) lines)"; else echo "many3 DIFFERS"; diff <(grep -iv checkpoint $D/m-base.out) <(grep -iv checkpoint $D/m-new.out) | head -6; fi
if cmp -s $D/h-base.out $D/h-new.out; then echo "heart side press identical ($(wc -l < $D/h-new.out) lines)"; else echo "heart side press DIFFERS"; diff $D/h-base.out $D/h-new.out | head -6; fi
for v in base new; do find $D/h-$v -type f -exec md5 -q {} \; | sort | md5 | sed "s/^/side-press files $v: /"; done
