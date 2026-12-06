#!/bin/bash
# timing-all.sh : final-vs-base then per-commit timing sessions (5 pairs each, alternating), summaries to timing/all.txt
S=$TMPDIR/balloonspace-claude/perf20b
BASE=$TMPDIR/balloonspace-claude/b9-frozen/release/sidepress-probe
F=$S/frozen
OUT=$S/timing/all.txt; : > "$OUT"
run() { echo "== $1 ($(date +%H:%M), load $(sysctl -n vm.loadavg))" >> "$OUT"; $S/tools/timing.sh "$1" "$2" "$3" "$4" >> "$OUT" 2>&1; echo "-- end $(date +%H:%M), load $(sysctl -n vm.loadavg)" >> "$OUT"; }
run final-vs-base "$BASE" "$F/D/sidepress-probe" 6
run A-vs-base "$BASE" "$F/A/sidepress-probe" 5
run B-vs-A "$F/A/sidepress-probe" "$F/B/sidepress-probe" 5
run C-vs-B "$F/B/sidepress-probe" "$F/C/sidepress-probe" 5
run D-vs-C "$F/C/sidepress-probe" "$F/D/sidepress-probe" 5
echo "== toggles v3tmp ($(date +%H:%M), load $(sysctl -n vm.loadavg))" >> "$OUT"
$S/tools/toggles.sh tog-v3 "$F/v3tmp/sidepress-probe" 6 none BS_F_NOLPT=1 BS_F_NOINTR=1 BS_F_NOBUILD=1 BS_F_NOPEER=1 >> "$OUT" 2>&1
echo DONE >> "$OUT"
