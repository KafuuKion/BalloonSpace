#!/usr/bin/env bash
# sum.sh <dir>: steady-state slide speed, true displacement speed, stored KE, sleep frames (frames 300-599)
for f in $1/*.csv; do case $f in *stages-*) continue;; esac
awk -F, -v n=$(basename $f .csv) 'NR>1 && $1>=300 {sv+=$14; d+=$23; ke+=$4; k++; if($20=="1") sl++} NR==302{x0=$12} END{if(k) printf "%-20s comvx %+8.5f disprms %.5f KE %.4f mJ dx300-600 %+7.2f mm asleep %d/%d\n", n, sv/k, d/k, ke/k*1e3, ($12-x0)*1000, sl, k}' $f; done
