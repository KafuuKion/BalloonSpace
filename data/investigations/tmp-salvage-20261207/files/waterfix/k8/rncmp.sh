#!/bin/bash
# rncmp.sh <dir>...: corner crossings (edges 65-79) and corner depth from the rabbit trace files
for d in "$@"; do
  f=$d/rabbit-cookie-air.txt
  n=$(grep -E '^f' "$f" | grep -c 'remote \["6[5-9]\|remote \["7')
  first=$(grep -E '^f' "$f" | grep -m1 'remote \["6[5-9]\|remote \["7' | cut -d' ' -f1)
  d360=$(grep '^f360 ' "$f" | awk '{print $7}')
  d420=$(grep '^f420 ' "$f" | awk '{print $7}')
  echo "$d: corner-crossing frames $n, first $first, depth f360 $d360 f420 $d420"
done
