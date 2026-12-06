import sys, math, importlib.util
spec = importlib.util.spec_from_file_location('jump', sys.path[0] + '/jump.py')
src = open(sys.path[0] + '/jump.py').read().split('\ndef main')[0]
ns = {}; exec(src, ns)
# usage: frames.py <bsol> <n0> <n1> : per frame centroid move (mm), max vertex move (mm), area ratio
fr = ns['read_bsol'](sys.argv[1]); a0 = fr[1][2]
out = []
for m in range(int(sys.argv[2]), int(sys.argv[3]) + 1):
    if m in fr and m - 1 in fr:
        (x0, y0), (x1, y1) = fr[m - 1][1], fr[m][1]
        v = max(math.hypot(p[0] - q[0], p[1] - q[1]) for p, q in zip(fr[m][3], fr[m - 1][3])) * 1000
        out.append(f"{m}:{math.hypot(x1-x0,y1-y0)*1000:.0f}/{v:.0f}/{fr[m][2]/a0:.2f}")
print(' '.join(out))
