#!/usr/bin/env python3
# phases.py <run> <dir>...: visible frames (excluding authored concave corners) per phase, near knot / elsewhere, peak
import csv, os, sys, collections
run = sys.argv[1]
for d in sys.argv[2:]:
    ph = collections.defaultdict(set); pk = collections.defaultdict(float); vs = collections.Counter()
    for e in csv.DictReader(open(os.path.join(d, run + '.events.csv'))):
        if e['visible'] != '1': continue
        try: a = float(e['authored_deg'])
        except ValueError: a = float('nan')
        if e['sign'] == '-' and a <= -30: continue
        k = e['phase'] + ('' if float(e['knot_mm']) < 8 else '*')
        ph[k].add(int(e['frame'])); pk[k] = max(pk[k], float(e['standoff_px'])); vs[e['v'] + e['sign']] += 1
    print(f'{os.path.basename(d):7} {run:22} ' + '  '.join(f'{k} {len(v)}/{pk[k]:.1f}' for k, v in sorted(ph.items())) + '   v:' + str(vs.most_common(3)))
