#!/bin/bash
# timing3.sh <label> <baseProbe> <newProbe> [pairs=6] [env...]: alternating base/new (order flips each pair); per run many20,
# many10 and many3 headless Core wall time (BS_WALLCLOCK=1, physics CPU ms/frame mean); load recorded. CSV + paired summary.
L=$1; B=$2; N=$3; K=${4:-6}; shift 4 2>/dev/null
R=~/Documents/Dev/BalloonSpace
O=$TMPDIR/balloonspace-claude/perf3/timing; mkdir -p "$O"; W=$O/$L-work; rm -rf "${W:?}"; mkdir -p "$W"
CSV=$O/$L.csv; echo "pair,variant,mode,mean_ms,max_ms,load1" > "$CSV"
one() { local p=$1 v=$2 P=$3 m=$4; shift 4
  local ld=$(sysctl -n vm.loadavg | awk '{print $2}')
  local line=$(env BS_WALLCLOCK=1 "$@" "$P" $R "$W/x" 0.6 0.4 3 0 $m 2>&1 | grep "physics CPU")
  local mean=$(echo "$line" | sed -E 's/.*physics CPU ([0-9.]+) ms\/frame mean, ([0-9.]+) max.*/\1/')
  local mx=$(echo "$line" | sed -E 's/.*physics CPU ([0-9.]+) ms\/frame mean, ([0-9.]+) max.*/\2/')
  echo "$p,$v,$m,$mean,$mx,$ld" >> "$CSV"; }
for p in $(seq 1 $K); do
  if [ $((p % 2)) = 1 ]; then order="base new"; else order="new base"; fi
  for m in many20 many10 many3; do for v in $order; do
    if [ $v = base ]; then P=$B; else P=$N; fi
    one $p $v "$P" $m "$@"
  done; done
done
python3 - "$CSV" <<'PY'
import csv, sys, statistics
rows = list(csv.DictReader(open(sys.argv[1])))
for m in ('many20', 'many10', 'many3'):
    get = lambda v: {r['pair']: float(r['mean_ms']) for r in rows if r['mode'] == m and r['variant'] == v and r['mean_ms']}
    b, n = get('base'), get('new'); ps = sorted(set(b) & set(n), key=int)
    d = [n[p] - b[p] for p in ps]
    ld = [float(r['load1']) for r in rows if r['mode'] == m]
    print('%-7s base median %.2f new median %.2f ms (%+.1f%%), paired diff median %+.2f ms, new lower %d/%d, load %.1f-%.1f' % (
        m, statistics.median(b.values()), statistics.median(n.values()),
        100 * (statistics.median(n.values()) / statistics.median(b.values()) - 1), statistics.median(d),
        sum(x < 0 for x in d), len(d), min(ld), max(ld)))
PY
