#!/usr/bin/env python3
# knotsplit.py <dir0> <dir1>: per run, visible frames excluding authored concave corners, split near-knot (knot_mm < 8) vs elsewhere
import csv, glob, os, sys
d0, d1 = sys.argv[1], sys.argv[2]
def load(p):
    near, far, pkn, pkf = set(), set(), 0.0, 0.0
    for e in csv.DictReader(open(p)):
        if e['visible'] != '1': continue
        try: a = float(e['authored_deg'])
        except ValueError: a = float('nan')
        if e['sign'] == '-' and a <= -30: continue
        st = float(e['standoff_px'])
        if float(e['knot_mm']) < 8: near.add(int(e['frame'])); pkn = max(pkn, st)
        else: far.add(int(e['frame'])); pkf = max(pkf, st)
    return len(near | far), len(near), pkn, len(far), pkf
print(f'{"run":24} | {"m0 all":>6} {"knot":>5} {"pk":>5} {"else":>5} {"pk":>5} | {"m1 all":>6} {"knot":>5} {"pk":>5} {"else":>5} {"pk":>5}')
for p in sorted(glob.glob(os.path.join(d0, '*.events.csv'))):
    n = os.path.basename(p)[:-len('.events.csv')]
    a, b = load(p), load(os.path.join(d1, n + '.events.csv'))
    print(f'{n:24} | {a[0]:6d} {a[1]:5d} {a[2]:5.2f} {a[3]:5d} {a[4]:5.2f} | {b[0]:6d} {b[1]:5d} {b[2]:5.2f} {b[3]:5d} {b[4]:5.2f}')
