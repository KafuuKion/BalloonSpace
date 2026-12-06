#!/bin/bash
# timing-k.sh <label> <probe> <baseKnobs> <newKnobs> [pairs=6] (copy of perf20b timing.sh; one probe, knob sets)
# Alternating base/new timing (order flips each pair). Per run: many20 wall (BS_WALLCLOCK=1, default parallel),
# many20 serial CPU (parbody=0, thread CPU clock), many3 wall and CPU. Records load averages.
# CSV: $TMPDIR/balloonspace-claude/perf20b/timing/<label>.csv
L=$1; P0=$2; BK=$3; NK=$4; K=${5:-6}
R=~/Documents/Dev/BalloonSpace
O=$TMPDIR/balloonspace-claude/watersleep/timing; mkdir -p "$O"; W=$O/$L-work; rm -rf "${W:?}"; mkdir -p "$W"
CSV=$O/$L.csv; echo "pair,variant,mode,mean_ms,max_ms,load1" > "$CSV"
one() { # pair variant probe mode env...
  local p=$1 v=$2 P=$3 m=$4; shift 4
  local ld=$(sysctl -n vm.loadavg | awk '{print $2}')
  local line=$(env "$@" "$P" $R "$W/x" 0.6 0.4 3 0 ${m%%-*} 2>&1 | grep "physics CPU")
  local mean=$(echo "$line" | sed -E 's/.*physics CPU ([0-9.]+) ms\/frame mean, ([0-9.]+) max.*/\1/')
  local mx=$(echo "$line" | sed -E 's/.*physics CPU ([0-9.]+) ms\/frame mean, ([0-9.]+) max.*/\2/')
  echo "$p,$v,$m,$mean,$mx,$ld" >> "$CSV"
}
for p in $(seq 1 $K); do
  if [ $((p % 2)) = 1 ]; then order="base new"; else order="new base"; fi
  for v in $order; do
    P=$P0; if [ $v = base ]; then KN=$BK; else KN=$NK; fi
    one $p $v "$P" many20-wall BS_WALLCLOCK=1 BS_KNOBS=$KN
    one $p $v "$P" many20-serialcpu BS_KNOBS=parbody=0${KN:+,$KN}
    one $p $v "$P" many3-wall BS_WALLCLOCK=1 BS_KNOBS=$KN
    one $p $v "$P" many3-cpu BS_KNOBS=$KN
  done
done
python3 - "$CSV" <<'PY'
import csv, sys, statistics, math
rows = list(csv.DictReader(open(sys.argv[1])))
def pct(xs, q):
    xs = sorted(xs); return xs[max(0, math.ceil(q * len(xs)) - 1)]
modes = sorted(set(r['mode'] for r in rows))
for m in modes:
    out = []
    for v in ('base', 'new'):
        xs = [float(r['mean_ms']) for r in rows if r['mode'] == m and r['variant'] == v and r['mean_ms']]
        ld = [float(r['load1']) for r in rows if r['mode'] == m and r['variant'] == v]
        out.append('%s median %.2f p95 %.2f (n=%d, load %.1f-%.1f)' % (v, statistics.median(xs), pct(xs, 0.95), len(xs), min(ld), max(ld)))
    b = [float(r['mean_ms']) for r in rows if r['mode'] == m and r['variant'] == 'base']
    n = [float(r['mean_ms']) for r in rows if r['mode'] == m and r['variant'] == 'new']
    pairs = sum(1 for p in set(r['pair'] for r in rows) if
        [float(r['mean_ms']) for r in rows if r['mode']==m and r['pair']==p and r['variant']=='new'][0] <
        [float(r['mean_ms']) for r in rows if r['mode']==m and r['pair']==p and r['variant']=='base'][0])
    print('%-17s %s | %s | new lower in %d/%d pairs, median change %+.1f%%' % (m, out[0], out[1], pairs, len(b),
          100 * (statistics.median(n) / statistics.median(b) - 1)))
PY
