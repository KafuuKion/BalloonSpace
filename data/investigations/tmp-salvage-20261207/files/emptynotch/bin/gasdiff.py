# gasdiff.py <baseDir> <newDir> <name...>: first frame where moles differ, max rel diff and phase there
import csv, glob, os, sys
b, n = sys.argv[1], sys.argv[2]
for name in sys.argv[3:]:
    pb = glob.glob(os.path.join(b, 'g*', 'reqj-%s.csv' % name))[0]
    pn = os.path.join(n, os.path.relpath(pb, b))
    A = list(csv.DictReader(open(pb))); B = list(csv.DictReader(open(pn)))
    first = None; worst = 0; wf = 0; wph = ''
    for x, y in zip(A, B):
        if x['moles'] != y['moles']:
            if first is None: first = (x['frame'], x['phase'], x['moles'], y['moles'])
            d = abs(float(x['moles']) - float(y['moles'])) / max(abs(float(x['moles'])), 1e-12)
            if d > worst: worst, wf, wph = d, x['frame'], x['phase']
    print(name, 'first', first, 'max rel %.4f%% f%s %s' % (worst * 100, wf, wph))
print(list(A[0].keys()))
