# mp.py <file.bsol> <frames a-b[:step]> <v,v,a-b...>: per frame, each vertex position (mm, relative to the
# first listed vertex's frame position is not used: absolute), contact mark (*), signed turn at the vertex (deg,
# + toward the body inside for a CCW outline) and the edge length to the next vertex (mm).
import sys, math, os
sys.path.insert(0, os.path.dirname(__file__))
from bsol import read
d = read(sys.argv[1])
fs = sys.argv[2]; step = 1
if ':' in fs: fs, step = fs.split(':'); step = int(step)
f0, f1 = (int(x) for x in fs.split('-')) if '-' in fs else (int(fs), int(fs))
vs = []
for part in sys.argv[3].split(','):
    if '-' in part:
        a, b = (int(x) for x in part.split('-')); vs += list(range(a, b + 1))
    else: vs.append(int(part))
for fr in d['frames']:
    if fr['n'] < f0 or fr['n'] > f1 or (fr['n'] - f0) % step: continue
    pts = fr['pts'][:fr['loops'][0]]; n = len(pts)
    con = set(v for v, _ in fr['contacts'])
    def turn(i):
        a, p, b = pts[(i - 1) % n], pts[i], pts[(i + 1) % n]
        u = (p[0] - a[0], p[1] - a[1]); w = (b[0] - p[0], b[1] - p[1])
        return math.degrees(math.atan2(u[0] * w[1] - u[1] * w[0], u[0] * w[0] + u[1] * w[1]))
    s = 'f%d %s' % (fr['n'], fr['phase'][:6])
    for v in vs:
        p = pts[v]; q = pts[(v + 1) % n]
        e = math.hypot(q[0] - p[0], q[1] - p[1]) * 1000
        s += ' | v%d%s (%.2f,%.2f) t%+.0f e%.2f' % (v, '*' if v in con else '', p[0] * 1000, p[1] * 1000, turn(v), e)
    print(s)
