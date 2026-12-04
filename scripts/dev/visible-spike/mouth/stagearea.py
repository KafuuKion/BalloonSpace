# stagearea.py <pos.log> rA,kA,lA,lB,kB,rB [frames a-b] [--sum]: per stage, the mouth piece area A6 (mm2),
# its change in this stage, rootA-lipA (needle base) and each mouth vertex's move (mm).
# --sum: per frame, the total A6 change contributed by each stage name (over its substeps).
import sys, re, collections
path = sys.argv[1]
six = [int(v) for v in sys.argv[2].split(',')]
rng = [a for a in sys.argv[3:] if '-' in a and not a.startswith('--')]
f0, f1 = (int(v) for v in rng[0].split('-')) if rng else (0, 10 ** 9)
summ = '--sum' in sys.argv

def area(ps):
    s = 0.0
    for k in range(len(ps)):
        x0, y0 = ps[k]; x1, y1 = ps[(k + 1) % len(ps)]
        s += x0 * y1 - x1 * y0
    return 0.5 * s

prev = None
tot = collections.OrderedDict()
curf = None
for line in open(path):
    m = re.match(r'stagepos f(\d+) (\S+) (.*)', line)
    if not m: continue
    f = int(m.group(1)); name = m.group(2)
    pos = {}
    for tok in m.group(3).split():
        v, xy = tok.split(':'); x, y = xy.split(','); pos[int(v)] = (float(x), float(y))
    if not all(v in pos for v in six): continue
    ps = [pos[v] for v in six]
    a = area(ps)
    if summ and f != curf:
        if curf is not None and f0 <= curf <= f1:
            print('f%d ' % curf + ' '.join('%s:%+.1f' % (k, v) for k, v in tot.items() if abs(v) > 0.05))
        tot = collections.OrderedDict(); curf = f
    if prev is not None:
        da = a - prev[0]
        if summ:
            tot[name] = tot.get(name, 0.0) + da
        elif f0 <= f <= f1:
            mv = ' '.join('%d(%+.2f,%+.2f)' % (v, pos[v][0] - prev[1][v][0], pos[v][1] - prev[1][v][1]) for v in six)
            base = ((pos[six[0]][0] - pos[six[2]][0]) ** 2 + (pos[six[0]][1] - pos[six[2]][1]) ** 2) ** 0.5
            print('f%d %-14s A6 %6.1f d %+6.1f base %5.2f | %s' % (f, name, a, da, base, mv))
    prev = (a, pos)
if summ and curf is not None and f0 <= curf <= f1:
    print('f%d ' % curf + ' '.join('%s:%+.1f' % (k, v) for k, v in tot.items() if abs(v) > 0.05))
