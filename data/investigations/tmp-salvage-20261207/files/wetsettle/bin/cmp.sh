#!/usr/bin/env bash
# cmp.sh <tag>...: settle (pure/mixed), knot-split spike frames and press summary vs ssf0 for each tag
W=/var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T/balloonspace-claude/wetsettle
for t in "$@"; do
  echo "######## $t"
  [ -d $W/out/$t ] && bash $W/bin/sum.sh $W/out/$t | grep -E 'pure|mixed'
  python3 $W/bin/knotsplit.py $W/outlines/ssf0 $W/outlines/$t | grep -v -- '-air '
  bash /var/folders/32/n7_zwmx166bgc_5ry7r8gplh0000gn/T/balloonspace-claude/waterfix/k8/presssum.sh $W/outlines/ssf0 $W/outlines/$t | grep water
  for f in $W/outlines/ssf0/*-air.events.csv; do cmp -s $f $W/outlines/$t/$(basename $f) || echo "AIR DIFF $(basename $f)"; done
done
