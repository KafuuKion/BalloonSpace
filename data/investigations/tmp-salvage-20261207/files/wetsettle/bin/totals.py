#!/usr/bin/env python3
# totals.py <outlinesdir>...: water runs, visible frames excluding authored concave corners: total, near knot (<8 mm), elsewhere,
# peaks, frames >= 4 px, and per run
import csv, glob, os, sys
for d in sys.argv[1:]:
    tot = [0, 0, 0, 0.0, 0.0, 0]
    per = []
    for p in sorted(glob.glob(os.path.join(d, '*-water.events.csv'))):
        near, far, big, pkn, pkf = set(), set(), set(), 0.0, 0.0
        for e in csv.DictReader(open(p)):
            if e['visible'] != '1': continue
            try: a = float(e['authored_deg'])
            except ValueError: a = float('nan')
            if e['sign'] == '-' and a <= -30: continue
            st = float(e['standoff_px']); f = int(e['frame'])
            if st >= 4: big.add(f)
            if float(e['knot_mm']) < 8: near.add(f); pkn = max(pkn, st)
            else: far.add(f); pkf = max(pkf, st)
        tot[0] += len(near | far); tot[1] += len(near); tot[2] += len(far); tot[3] = max(tot[3], pkn); tot[4] = max(tot[4], pkf); tot[5] += len(big)
        per.append(len(near | far))
    print(f'{os.path.basename(d):8} all {tot[0]:5d} knot {tot[1]:5d} (pk {tot[3]:5.2f}) else {tot[2]:4d} (pk {tot[4]:5.2f}) >=4px {tot[5]:4d} | ' + ' '.join(f'{x:4d}' for x in per))
print('runs: ' + ' '.join(os.path.basename(p)[:-len('-water.events.csv')] for p in sorted(glob.glob(os.path.join(sys.argv[1], '*-water.events.csv')))))
