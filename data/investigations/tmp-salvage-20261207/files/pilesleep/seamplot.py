import sys, csv, collections, math
# seamplot.py <outlines> <frames.csv> <png> [label]: per-vertex seam jag over the hold, zoomed seam plot
outl, fcsv, png = sys.argv[1:4]; label = sys.argv[4] if len(sys.argv) > 4 else ''
phase = {}
for r in csv.DictReader(open(fcsv)): phase[int(r['frame'])] = r['phase']
fr = collections.defaultdict(dict)
for line in open(outl):
    n, k, li, pts = line.rstrip('\n').split(',', 3)
    if li != '0': continue
    fr[int(n)][int(k)] = [tuple(map(float, p.split())) for p in pts.split(';')]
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
def dloop(p, l): return min(segd(p, l[i], l[(i+1) % len(l)]) for i in range(len(l)))
def sc(l, i):
    a, b = l[i-1], l[(i+1) % len(l)]; cx, cy = b[0]-a[0], b[1]-a[1]; L = math.hypot(cx, cy)
    return (cx*(l[i][1]-a[1]) - cy*(l[i][0]-a[0]))/L if L > 1e-12 else 0
def jag(l, i): n = len(l); return abs(sc(l, i) - 0.5*(sc(l, (i-1) % n) + sc(l, (i+1) % n)))
per = collections.defaultdict(lambda: [0.0, 0]); tot = [0.0, 0]; holds = sorted(n for n in fr if phase.get(n) == 'hold')
byframe = []
for n in holds:
    ls = fr[n]; fs = [0.0, 0]
    for k in (0, 1):
        own, peer = ls[k], ls[1-k]
        for i in range(len(own)):
            if inside(own[i], peer) or dloop(own[i], peer) < 0.003:
                j = jag(own, i) * 1000; per[(k, i)][0] += j; per[(k, i)][1] += 1; tot[0] += j; tot[1] += 1; fs[0] += j; fs[1] += 1
    byframe.append((n, fs[0]/max(fs[1], 1), fs[1]))
print(label, 'hold frames', len(holds), 'mean %.3f over %d' % (tot[0]/max(tot[1], 1), tot[1]))
for k in (0, 1):
    vs = sorted(((s/c, c, i) for (kk, i), (s, c) in per.items() if kk == k), key=lambda x: -x[0]*x[1])
    print(' balloon', k, 'contact vertices', len(vs), 'top (vertex: mean jag mm x frames):', ' '.join('%d:%.1fx%d' % (i, m, c) for m, c, i in vs[:10]))
print(' per 20 hold frames (mean, n):', ' '.join('%.1f/%d' % (sum(b[1]*b[2] for b in byframe[s:s+20])/max(sum(b[2] for b in byframe[s:s+20]), 1), sum(b[2] for b in byframe[s:s+20])//20) for s in range(0, len(byframe), 20)))
try:
    import matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt
    n = holds[-1]; ls = fr[n]
    fig, ax = plt.subplots(figsize=(7, 7))
    for k, col in ((0, 'tab:red'), (1, 'tab:blue')):
        l = ls[k] + [ls[k][0]]; ax.plot([p[0] for p in l], [p[1] for p in l], '-', color=col, lw=0.8)
        own, peer = ls[k], ls[1-k]
        cv = [i for i in range(len(own)) if inside(own[i], peer) or dloop(own[i], peer) < 0.003]
        sc_ = ax.scatter([own[i][0] for i in cv], [own[i][1] for i in cv], c=[jag(own, i)*1000 for i in cv], s=14, cmap='viridis', vmin=0, vmax=15)
        for i in range(0, len(own), 10): ax.annotate(str(i), own[i], fontsize=6, color=col)
    xs = [p[0] for k in (0, 1) for p in ls[k]]; ys = [p[1] for k in (0, 1) for p in ls[k]]
    ax.set_aspect('equal'); fig.colorbar(sc_, ax=ax, shrink=0.6, label='jag mm'); ax.set_title('%s frame %d (last hold)' % (label, n))
    fig.savefig(png, dpi=110, bbox_inches='tight')
except Exception as e: print('plot failed', e)
