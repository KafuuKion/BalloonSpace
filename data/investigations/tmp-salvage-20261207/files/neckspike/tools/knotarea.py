# knotarea.py <file.bsol> [f0-f1] [step]: per frame, mouth piece areas (mm2) and widths (mm).
#  A6 = polygon rootA,knotA,lipA,lipB,knotB,rootB (the throat beyond the root chord)
#  A4 = quad knotA,lipA,lipB,knotB (the knot proper)
#  rA-lA = |rootA-lipA|, kA-kB, rA-rB; contacts among the six marked
import sys
sys.path.insert(0, __import__('os').path.dirname(__file__))
from bsol import read

def area(ps):
    s = 0.0
    for k in range(len(ps)):
        x0, y0 = ps[k]; x1, y1 = ps[(k + 1) % len(ps)]
        s += x0 * y1 - x1 * y0
    return 0.5 * s * 1e6

def dist(a, b): return ((a[0] - b[0]) ** 2 + (a[1] - b[1]) ** 2) ** 0.5 * 1000

d = read(sys.argv[1])
rng = sys.argv[2] if len(sys.argv) > 2 else None
step = int(sys.argv[3]) if len(sys.argv) > 3 else 1
f0, f1 = (int(v) for v in rng.split('-')) if rng else (0, 10 ** 9)
rA, kA, lA, lB, kB, rB = d['nozzle']
print('nozzle rootA knotA lipA lipB knotB rootB =', d['nozzle'])
print('frame phase     A6     A4  rA-lA  kA-lA  kA-kB  rA-rB  rA-kA  contacts')
for fr in d['frames']:
    if not (f0 <= fr['n'] <= f1) or (fr['n'] - f0) % step: continue
    p = fr['pts']
    cv = set(c[0] for c in fr['contacts'])
    six = [rA, kA, lA, lB, kB, rB]
    print('%5d %-8s %6.1f %6.1f %6.2f %6.2f %6.2f %6.2f %6.2f  %s' % (
        fr['n'], fr['phase'][:8], area([p[v] for v in six]), area([p[v] for v in six[1:5]]),
        dist(p[rA], p[lA]), dist(p[kA], p[lA]), dist(p[kA], p[kB]), dist(p[rA], p[rB]), dist(p[rA], p[kA]),
        ''.join('x' if v in cv else '.' for v in six)))
