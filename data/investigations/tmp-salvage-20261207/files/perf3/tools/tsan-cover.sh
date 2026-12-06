#!/bin/bash
# tsan-cover.sh <label> <mode> <delay> <sampleSec> <total> : TSan probe run; sample <sampleSec> s after <delay> s, stop at <total> s;
# report count and which new-stage symbols the sample saw
S=$TMPDIR/balloonspace-claude/perf3
P=$S/build-tsan/debug/sidepress-probe
R=~/Documents/Dev/BalloonSpace/data/worktrees/perf3
L=$1; M=$2; D=$3; SS=$4; T=$5
O=$S/tsan/$L-$M; rm -rf "$O"; mkdir -p "$O"
env BS_DRAG_SETTLE=1 TSAN_OPTIONS="halt_on_error=0 history_size=4" "$P" "$R" "$O" 0.6 0.4 3 0 "$M" > "$O.log" 2>&1 &
pid=$!; t0=$(date +%s)
sleep $D
sample $pid $SS 1 -file "$O.sample.txt" >/dev/null 2>&1
st=finished
while kill -0 $pid 2>/dev/null; do
  if [ $(( $(date +%s) - t0 )) -ge $T ]; then st=stopped; kill $pid; break; fi
  sleep 5
done
wait $pid 2>/dev/null; rc=$?
echo "$L $M $st rc=$rc secs=$(( $(date +%s) - t0 )) tsan_reports=$(grep -c 'WARNING: ThreadSanitizer' "$O.log")"
echo "sample hits: freeWallGap=$(grep -c keepFreeWallGap "$O.sample.txt") freeWallGapInWorkers=$(grep -c "closure.*keepFreeWallGap\|keepFreeWallGap.*closure" "$O.sample.txt") fused=$(grep -c prepareInternalToEndpointConcurrently "$O.sample.txt") forEachBody=$(grep -c forEachBodyConcurrently "$O.sample.txt")"
