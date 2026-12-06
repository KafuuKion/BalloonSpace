#!/bin/bash
# tsan.sh <label> <modes...> : run the TSan debug probe for each mode, log stderr+stdout, count reports
S=$TMPDIR/balloonspace-claude/perf20b
P=$S/build-tsan/debug/sidepress-probe
R=~/Documents/Dev/BalloonSpace/data/worktrees/perf20b
L=$1; shift
for m in "$@"; do
  O=$S/tsan/$L-$m; mkdir -p "$O"
  t0=$(date +%s)
  env BS_DRAG_SETTLE=3 TSAN_OPTIONS="halt_on_error=0 history_size=4" "$P" "$R" "$O" 0.6 0.4 3 0 "$m" > "$O.log" 2>&1
  rc=$?
  echo "$L $m rc=$rc secs=$(( $(date +%s) - t0 )) tsan_reports=$(grep -c 'WARNING: ThreadSanitizer' "$O.log") summary=$(grep -c 'SUMMARY: ThreadSanitizer' "$O.log")"
done
