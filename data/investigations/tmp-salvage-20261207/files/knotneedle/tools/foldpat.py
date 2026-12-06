# foldpat.py <file.bsol> f0-f1 [step] [k]: for the k neck vertices beyond each root, their position along the
# knot bar (s, mm from knotA toward knotB; bar length L) -- a neck vertex with 0 < s < L lies alongside the
# knot (folded neck). Also A6 and contact marks as in neckpat.py.
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
from bsol import read
from neckpat import area, facedist

d = read(sys.argv[1]); nz = d['nozzle']
a, b = (int(v) for v in sys.argv[2].split('-'))
step = int(sys.argv[3]) if len(sys.argv) > 3 else 1
k = int(sys.argv[4]) if len(sys.argv) > 4 else 4
rA, kA, kB, rB = nz[0], nz[1], nz[-2], nz[-1]
for fr in d['frames']:
    if fr['n'] < a or fr['n'] > b or (fr['n'] - a) % step: continue
    n = fr['loops'][0]; P = fr['pts']; cv = set(c[0] for c in fr['contacts'])
    ax, ay = P[kA]; bx, by = P[kB]
    L = ((bx - ax) ** 2 + (by - ay) ** 2) ** 0.5
    tx, ty = (bx - ax) / L, (by - ay) / L
    s = lambda v: ((P[v][0] - ax) * tx + (P[v][1] - ay) * ty) * 1000
    mk = lambda v: ('*' if v in cv else '')
    na = ' '.join('%.1f%s' % (s((rA - j) % n), mk((rA - j) % n)) for j in range(1, k + 1))
    nb = ' '.join('%.1f%s' % (s((rB + j) % n), mk((rB + j) % n)) for j in range(1, k + 1))
    print('f%-4d %-6s A6 %5.1f L %4.1f  rA s %5.1f  neckA %s | rB s %5.1f  neckB %s' % (fr['n'], fr['phase'], area([P[v] for v in nz]), L * 1000, s(rA), na, s(rB), nb))
