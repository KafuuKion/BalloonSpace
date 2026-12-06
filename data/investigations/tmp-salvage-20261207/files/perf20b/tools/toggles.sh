#!/bin/bash
# toggles.sh <label> <probe> <rounds> <envspec>...  -> many20 wall ms/frame per toggle setting, interleaved per round.
# envspec examples: "none" "BS_F_NOGAS=1" "BS_F_NOTAIL=1,BS_F_NOINTR=1"
L=$1; P=$2; K=$3; shift 3
R=~/Documents/Dev/BalloonSpace
O=$TMPDIR/balloonspace-claude/perf20b/timing; mkdir -p "$O"; W=$O/$L-work; rm -rf "${W:?}"; mkdir -p "$W"
CSV=$O/$L.csv; echo "round,spec,mean_ms,max_ms,load1" > "$CSV"
specs=("$@"); ns=${#specs[@]}
for r in $(seq 1 $K); do
  # rotate the order each round so no setting always runs first
  for q in $(seq 0 $((ns - 1))); do
    spec=${specs[$(( (q + r - 1) % ns ))]}
    envs=(BS_WALLCLOCK=1)
    if [ "$spec" != none ]; then IFS=, read -ra extra <<< "$spec"; envs+=("${extra[@]}"); fi
    ld=$(sysctl -n vm.loadavg | awk '{print $2}')
    line=$(env "${envs[@]}" "$P" $R "$W/x" 0.6 0.4 3 0 many20 2>&1 | grep "physics CPU")
    mean=$(echo "$line" | sed -E 's/.*physics CPU ([0-9.]+) ms\/frame mean, ([0-9.]+) max.*/\1/')
    mx=$(echo "$line" | sed -E 's/.*physics CPU ([0-9.]+) ms\/frame mean, ([0-9.]+) max.*/\2/')
    echo "$r,$spec,$mean,$mx,$ld" >> "$CSV"
  done
done
python3 - "$CSV" <<'PY'
import csv, sys, statistics
rows = list(csv.DictReader(open(sys.argv[1])))
specs = []
for r in rows:
    if r['spec'] not in specs: specs.append(r['spec'])
for s in specs:
    xs = [float(r['mean_ms']) for r in rows if r['spec'] == s and r['mean_ms']]
    ld = [float(r['load1']) for r in rows if r['spec'] == s]
    print('%-40s median %.2f  min %.2f  max %.2f  n=%d  load %.1f-%.1f' % (s, statistics.median(xs), min(xs), max(xs), len(xs), min(ld), max(ld)))
PY
