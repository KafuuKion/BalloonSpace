#!/bin/bash
# wettime.sh <label> <pairs> : P3WetHashTests runs alternating base/new builds (order flips each pair); per-family wet/dry ms/frame
P3=$TMPDIR/balloonspace-claude/perf3; W=~/Documents/Dev/BalloonSpace/data/worktrees/perf3
L=$1; K=${2:-4}; O=$P3/timing/$L.txt; : > $O
cd $W
for p in $(seq 1 $K); do
  if [ $((p % 2)) = 1 ]; then order="base new"; else order="new base"; fi
  for v in $order; do
    ld=$(sysctl -n vm.loadavg | awk '{print $2}')
    BS_P3_WET=1 BALLOON_SWIFTPM_SCRATCH_PATH=$P3/tbuild-$v bash scripts/dev/run_release_tests.sh --skip-build --filter P3WetHashTests 2>&1 \
      | grep "\[p3wet\]" | sed "s/^/pair $p $v load $ld /" >> $O
  done
done
python3 - $O <<'PY'
import sys, re, statistics, collections
rows = collections.defaultdict(list)
for l in open(sys.argv[1]):
    m = re.search(r'pair (\d+) (\w+) load ([\d.]+) .*\[p3wet\] (\S+) run \d+ hash (\w+) wet (\d+) frames ([\d.]+) ms/frame dry (\d+) frames ([\d.]+) ms/frame refusals (\d+)', l)
    if m: rows[(m.group(4), m.group(2))].append((int(m.group(1)), float(m.group(7)), float(m.group(9)), m.group(5), float(m.group(3))))
fams = sorted(set(f for f, _ in rows))
tb = tn = 0
for f in fams:
    b = rows[(f,'base')]; n = rows[(f,'new')]
    bw = statistics.median(x[1] for x in b); nw = statistics.median(x[1] for x in n)
    bd = statistics.median(x[2] for x in b); nd = statistics.median(x[2] for x in n)
    lower = sum(1 for (pb, wb, *_ ) in b for (pn, wn, *_) in n if pb == pn and wn < wb)
    hashes = set(x[3] for x in b + n)
    print('%-14s wet base %.2f new %.2f ms/frame (%+.0f%%, new lower %d/%d) | dry base %.2f new %.2f | hashes %s' % (f, bw, nw, 100*(nw/bw-1), lower, len(b), bd, nd, 'same' if len(hashes) == 1 else 'DIFFER ' + str(hashes)))
lds = [x[4] for v in rows.values() for x in v]
print('load %.1f-%.1f' % (min(lds), max(lds)))
PY
