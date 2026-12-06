# cmpspk.py <dirA> <dirB> : per-case visible spike frames/peak (outward + inward not at authored cleft), all phases but 'before'
import csv, os, sys, glob
def load(d):
    out = {}
    for p in glob.glob(os.path.join(d, 'vsp', '*.events.csv')):
        lab = os.path.basename(p)[:-len('.events.csv')]
        fr, pk = set(), 0.0
        for e in csv.DictReader(open(p)):
            if e['visible'] != '1' or e.get('phase') == 'before': continue
            try: a = float(e['authored_deg'])
            except ValueError: a = float('nan')
            if e['sign'] == '-' and a <= -30: continue
            fr.add(int(e['frame'])); pk = max(pk, float(e['standoff_px']))
        out[lab] = (len(fr), pk)
    return out
a, b = load(sys.argv[1]), load(sys.argv[2])
keys = sorted(set(a) & set(b))
worse = [k for k in keys if b[k][1] > a[k][1] + 0.5 or b[k][0] > a[k][0] + 5]
better = [k for k in keys if a[k][1] > b[k][1] + 0.5 or a[k][0] > b[k][0] + 5]
print(f"{len(keys)} cases; worse {len(worse)}, better {len(better)}")
for n, d in (('A', a), ('B', b)):
    V = [d[k] for k in keys]
    print(n, 'cases with spikes', sum(v[0] > 0 for v in V), 'frames', sum(v[0] for v in V), 'pk', max(v[1] for v in V),
          '| cases pk>=4', sum(v[1] >= 4 for v in V), 'pk>=8', sum(v[1] >= 8 for v in V))
if '-v' in sys.argv:
    for k in worse: print('worse ', f"{k:40} {a[k][0]:4}/{a[k][1]:4.1f} -> {b[k][0]:4}/{b[k][1]:4.1f}")
    for k in better: print('better', f"{k:40} {a[k][0]:4}/{a[k][1]:4.1f} -> {b[k][0]:4}/{b[k][1]:4.1f}")
