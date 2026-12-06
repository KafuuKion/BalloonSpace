#!/usr/bin/env python3
# evsplit.py <dir0> <dir1> <name>...: visible frames split by phase / sign / authored concave / contact / wall
import csv, sys, os, collections
d0, d1 = sys.argv[1], sys.argv[2]
for name in sys.argv[3:]:
    print(f'== {name}')
    for lab, d in (('m0', d0), ('m1', d1)):
        cats = collections.defaultdict(set); pk = collections.defaultdict(float); verts = collections.Counter()
        for e in csv.DictReader(open(os.path.join(d, name + '.events.csv'))):
            if e['visible'] != '1': continue
            try: a = float(e['authored_deg'])
            except ValueError: a = float('nan')
            kind = 'out' if e['sign'] == '+' else ('in-authored' if a <= -30 else 'in-new')
            key = f"{e['phase']:>8} {kind:12} c{e['contact']} w{e['wall']}"
            cats[key].add(int(e['frame'])); pk[key] = max(pk[key], float(e['standoff_px']))
            if kind != 'in-authored': verts[(kind, e['v'])] += 1
        allf = set().union(*cats.values()) if cats else set()
        nonauth = set().union(*[v for k, v in cats.items() if 'in-authored' not in k]) if cats else set()
        print(f'  {lab}: visible frames {len(allf)}, excluding authored concave corners {len(nonauth)}')
        for k in sorted(cats): print(f'     {k}  frames {len(cats[k]):4d} peak {pk[k]:5.2f}')
        print('     top vertices', verts.most_common(6))
