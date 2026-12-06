#!/bin/bash
# why.sh <dir>...: per settle trace CSV, first frame asleep and sleep-ineligibility counts
for d in "$@"; do
  for f in "$d"/*.csv; do
    b=$(basename "$f" .csv)
    case "$b" in stages*) continue;; esac
    r=$(awk -F, 'NR>1{c[$25]++; if($20==1 && s=="") s=$1} NR==2{w=$2;m=$3} END{printf "water=%.2e moles=%.3f asleepAt=%s ", w,m,s; for(k in c) printf "%s:%d ",k,c[k]}' "$f")
    echo "$(basename $d) $b $r"
  done
done
