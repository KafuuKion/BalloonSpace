# mechA.py <label:vspdir>...: visible outward frames split by knot distance (knot_mm <= 15: mechanism A,
# knot-local; at a window face = any run vertex in contact) and the rest; new inward frames; peaks.
import csv, glob, os, sys
FAMS = ['round', 'heart', 'donut', 'bunny', 'notes', 'rabbit-cookie', 'treble']
def load(d):
    r = {}
    for path in glob.glob(os.path.join(d, '*.events.csv')):
        name = os.path.basename(path)[:-len('.events.csv')]
        fam = next(f for f in sorted(FAMS, key=len, reverse=True) if name.startswith(f + '-'))
        A, Aw, O, I = set(), set(), set(), set()
        pkA = 0.0
        for e in csv.DictReader(open(path)):
            if e['visible'] != '1': continue
            f = int(e['frame']); st = float(e['standoff_px'])
            try: a = float(e['authored_deg'])
            except ValueError: a = float('nan')
            if e['sign'] == '+':
                if float(e['knot_mm']) <= 15:
                    A.add(f); pkA = max(pkA, st)
                    if e['contact'] != '0': Aw.add(f)
                else: O.add(f)
            elif not a <= -30: I.add(f)
        r[(fam, name[len(fam) + 1:])] = (A, Aw, O, I, pkA)
    return r
specs = [a.split(':', 1) for a in sys.argv[1:]]
data = [(l, load(d)) for l, d in specs]
keys = set.intersection(*[set(d) for _, d in data])
print('%-10s %6s %6s %6s %6s %6s %5s' % ('label', 'A', 'Awin', 'Afree', 'other', 'inw', 'pkA'))
for l, d in data:
    A = sum(len(d[k][0]) for k in keys); Aw = sum(len(d[k][1]) for k in keys)
    O = sum(len(d[k][2] - d[k][0]) for k in keys); I = sum(len(d[k][3]) for k in keys)
    pk = max(d[k][4] for k in keys)
    print('%-10s %6d %6d %6d %6d %6d %5.1f' % (l[:10], A, Aw, A - Aw, O, I, pk))
if '--fam' in os.environ.get('MECHA', ''):
    for k in sorted(keys):
        print('%-14s %-8s ' % k + ' '.join('%4d/%4d' % (len(d[k][0]), len(d[k][3])) for _, d in data))
