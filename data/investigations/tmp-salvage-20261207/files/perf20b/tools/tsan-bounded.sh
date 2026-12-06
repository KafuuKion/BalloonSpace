#!/bin/bash
# tsan-bounded.sh <label> <mode> <seconds> : run the TSan debug probe for at most <seconds>, then stop it; count reports
S=$TMPDIR/balloonspace-claude/perf20b
P=$S/build-tsan/debug/sidepress-probe
R=~/Documents/Dev/BalloonSpace/data/worktrees/perf20b
L=$1; M=$2; T=$3
O=$S/tsan/$L-$M; mkdir -p "$O"
env BS_DRAG_SETTLE=1 TSAN_OPTIONS="halt_on_error=0 history_size=4" "$P" "$R" "$O" 0.6 0.4 3 0 "$M" > "$O.log" 2>&1 &
pid=$!; t0=$(date +%s); st=finished
while kill -0 $pid 2>/dev/null; do
  if [ $(( $(date +%s) - t0 )) -ge $T ]; then st=stopped; sample $pid 1 -file "$O.sample.txt" >/dev/null 2>&1; kill $pid; break; fi
  sleep 5
done
wait $pid; rc=$?
echo "$L $M $st rc=$rc secs=$(( $(date +%s) - t0 )) tsan_reports=$(grep -c 'WARNING: ThreadSanitizer' "$O.log")"
