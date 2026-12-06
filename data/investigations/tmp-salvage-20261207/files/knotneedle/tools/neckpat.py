# neckpat.py <file.bsol> f0-f1 [step] [k]: per frame, the k vertices beyond each root and the mouth piece:
# 'X' contact and within 0.3 mm of a window face, 'x' contact, 'o' on a face (<0.3 mm) without contact,
# '.' free; '|' marks the piece. Also A6 (mm2) and the distance (mm) of rootA/rootB from the nearest face.
import sys, os
sys.path.insert(0, os.path.dirname(__file__))
from bsol import read

def area(ps):
    s = 0.0
    for k in range(len(ps)):
        x0, y0 = ps[k]; x1, y1 = ps[(k + 1) % len(ps)]
        s += x0 * y1 - x1 * y0
    return 0.5 * s * 1e6

def facedist(p, ws):
    best = 1e9
    for (x, y, w, h, _) in ws:
        dx = max(x - p[0], 0, p[0] - (x + w)); dy = max(y - p[1], 0, p[1] - (y + h))
        if dx == 0 and dy == 0:
            d = min(p[0] - x, x + w - p[0], p[1] - y, y + h - p[1])  # inside: depth
        else:
            d = (dx * dx + dy * dy) ** 0.5
        best = min(best, d)
    return best * 1000

d = read(sys.argv[1]); nz = d['nozzle']
a, b = (int(v) for v in sys.argv[2].split('-'))
step = int(sys.argv[3]) if len(sys.argv) > 3 else 1
k = int(sys.argv[4]) if len(sys.argv) > 4 else 10
rA, rB = nz[0], nz[-1]
for fr in d['frames']:
    if fr['n'] < a or fr['n'] > b or (fr['n'] - a) % step: continue
    n = fr['loops'][0]; P = fr['pts']; cv = set(c[0] for c in fr['contacts'])
    def m(v):
        fd = facedist(P[v], fr['windows'])
        return ('X' if fd < 0.3 else 'x') if v in cv else ('o' if fd < 0.3 else '.')
    before = ''.join(m((rA - j) % n) for j in range(k, 0, -1))
    piece = ''.join(m(v) for v in nz)
    after = ''.join(m((rB + j) % n) for j in range(1, k + 1))
    print('f%-4d %-6s A6 %5.1f  %s|%s|%s  rA %.2f rB %.2f' % (fr['n'], fr['phase'], area([P[v] for v in nz]), before, piece, after,
          facedist(P[rA], fr['windows']), facedist(P[rB], fr['windows'])))
