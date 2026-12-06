import sys, csv, collections, math
# seamtime.py <outlines> <frames.csv> [step]: seam jag mean/count per block of frames over all phases
outl, fcsv = sys.argv[1:3]; step = int(sys.argv[3]) if len(sys.argv) > 3 else 25
phase = {int(r['frame']): r['phase'] for r in csv.DictReader(open(fcsv))}
fr = collections.defaultdict(dict)
for line in open(outl):
    n, k, li, pts = line.rstrip('\n').split(',', 3)
    if li == '0': fr[int(n)][int(k)] = [tuple(map(float, p.split())) for p in pts.split(';')]
def inside(p, poly):
    x, y = p; odd = False
    for i in range(len(poly)):
        a, b = poly[i], poly[(i + 1) % len(poly)]
        if (a[1] > y) != (b[1] > y) and x < a[0] + (y - a[1]) * (b[0] - a[0]) / (b[1] - a[1]): odd = not odd
    return odd
def segd(p, a, b):
    ax, ay = b[0]-a[0], b[1]-a[1]; L = ax*ax+ay*ay
    t = 0 if L == 0 else max(0, min(1, ((p[0]-a[0])*ax+(p[1]-a[1])*ay)/L))
    return math.hypot(p[0]-a[0]-t*ax, p[1]-a[1]-t*ay)
def sc(l, i):
    a, b = l[i-1], l[(i+1) % len(l)]; cx, cy = b[0]-a[0], b[1]-a[1]; L = math.hypot(cx, cy)
    return (cx*(l[i][1]-a[1]) - cy*(l[i][0]-a[0]))/L if L > 1e-12 else 0
def jag(l, i): n = len(l); return abs(sc(l, i) - 0.5*(sc(l, (i-1) % n) + sc(l, (i+1) % n)))
out = []
frames = sorted(fr)
for s in range(0, len(frames), step):
    tot = [0.0, 0]
    for n in frames[s:s+step]:
        ls = fr[n]
        if len(ls) < 2: continue
        for k in (0, 1):
            own, peer = ls[k], ls[1-k]
            for i in range(len(own)):
                if inside(own[i], peer) or min(segd(own[i], peer[j], peer[(j+1) % len(peer)]) for j in range(len(peer))) < 0.003:
                    tot[0] += jag(own, i)*1000; tot[1] += 1
    if tot[1]: out.append('%d%s:%.1f/%d' % (frames[s], phase.get(frames[s], '?')[0], tot[0]/tot[1], tot[1]//step))
print(' '.join(out))
