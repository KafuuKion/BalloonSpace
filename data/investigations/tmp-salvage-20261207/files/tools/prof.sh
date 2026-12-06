#!/bin/bash
# usage: prof.sh <label> <mode> [delay s] [seconds] [knobs] -> samples a running probe, prints the top self-time symbols (demangled).
L=$1; M=$2; D=${3:-3}; S=${4:-8}; K=${5:-}
P=${PROBE:-$TMPDIR/balloonspace-claude/build/release/sidepress-probe}
O=$TMPDIR/balloonspace-claude/prof/$L; rm -rf $O; mkdir -p $O/run
env BS_KNOBS="$K" "$P" ~/Documents/Dev/BalloonSpace $O/run 0.6 0.4 3 0 $M > $O/probe.log 2>&1 &
PID=$!
sleep $D
sample $PID $S -file $O/sample.txt >/dev/null 2>&1
wait $PID
python3 - "$O/sample.txt" <<'PY'
import sys, re, subprocess
lines = open(sys.argv[1]).read().split('\n')
i = next(k for k, l in enumerate(lines) if l.startswith('Sort by top of stack'))
rows = []
for l in lines[i+1:]:
    m = re.match(r'\s+(.*?)\s+\(in ([^)]+)\)\s+(\d+)\s*$', l)
    if m: rows.append((int(m.group(3)), m.group(1), m.group(2)))
tot = sum(r[0] for r in rows)
names = subprocess.run(['swift', 'demangle', '--simplified', '--compact'], input='\n'.join(r[1] for r in rows[:30]), capture_output=True, text=True).stdout.split('\n')
print('total samples', tot)
for (n, _, lib), nm in zip(rows[:30], names):
    print('%5d %5.1f%%  %-14s %s' % (n, 100.0 * n / tot, lib[:14], nm[:150]))
PY
grep -v '^{' $O/probe.log | tail -3
