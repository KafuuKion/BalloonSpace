# vcmp.py <label:vspdir>...  visible outward / new-inward frames and peak px per family x scenario (common files only)
import csv, glob, os, sys
FAMS = ['round', 'heart', 'donut', 'bunny', 'notes', 'rabbit-cookie', 'treble']
specs = [a.split(':', 1) for a in sys.argv[1:]]
def load(d):
    r = {}
    for path in glob.glob(os.path.join(d, '*.events.csv')):
        name = os.path.basename(path)[:-len('.events.csv')]
        fam = next(f for f in sorted(FAMS, key=len, reverse=True) if name.startswith(f + '-'))
        scen = name[len(fam) + 1:]
        out, inn, pk, ipk = set(), set(), 0.0, 0.0
        for e in csv.DictReader(open(path)):
            if e['visible'] != '1': continue
            st = float(e['standoff_px'])
            try: a = float(e['authored_deg'])
            except ValueError: a = float('nan')
            if e['sign'] == '+': out.add(int(e['frame'])); pk = max(pk, st)
            elif not a <= -30: inn.add(int(e['frame'])); ipk = max(ipk, st)
        r[(fam, scen)] = (len(out), pk, len(inn), ipk)
    return r
data = [(l, load(d)) for l, d in specs]
keys = sorted(set.intersection(*[set(d) for _, d in data]), key=lambda k: (k[1], FAMS.index(k[0])))
print(f'{"family":14} {"scen":8}' + ''.join(f' | {l[:10]:>10} out pk  inn pk' for l, _ in data))
tot = [[0, 0.0, 0, 0.0] for _ in data]
for k in keys:
    row = f'{k[0]:14} {k[1]:8}'
    for i, (_, d) in enumerate(data):
        o, pk, n, ipk = d[k]; row += f' | {o:>10} {pk:4.1f} {n:>4} {ipk:4.1f}'
        tot[i][0] += o; tot[i][1] = max(tot[i][1], pk); tot[i][2] += n; tot[i][3] = max(tot[i][3], ipk)
    print(row)
print(f'{"total":23}' + ''.join(f' | {t[0]:>10} {t[1]:4.1f} {t[2]:>4} {t[3]:4.1f}' for t in tot))
