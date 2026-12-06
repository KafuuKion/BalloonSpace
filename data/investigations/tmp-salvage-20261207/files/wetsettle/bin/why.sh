#!/usr/bin/env bash
# why.sh <dir> <name>...: sleep reasons (frames 300-599), max moved and drift
for f in "${@:2}"; do
  awk -F, -v n="$f" 'NR>1 && $1>=300 {c[$25]++; if($26>m) m=$26; if($27>d) d=$27} END{printf "%s:", n; for(k in c) printf " %s=%d", k, c[k]; printf " | moved max %g drift max %g\n", m, d}' "$1/$f.csv"
done
