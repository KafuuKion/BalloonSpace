import sys, math, csv, os
src = open(sys.path[0] + '/jump.py').read().split('\ndef main')[0]
ns = {}; exec(src, ns)
# usage: maxmove.py <slow dir> <tag>...: per recovered case, recovered frame and its next 30: largest per-frame
# area-centroid move, vertex-mean move and vertex move (mm)
root = sys.argv[1]
for t in sys.argv[2:]:
    print('==', t)
    rows = list(csv.reader(open(f'{root}/{t}.csv'))); hdr = rows[1]
    for r in rows[2:]:
        if len(r) != len(hdr): continue
        d = dict(zip(hdr, r))
        if d['recovered'] == '0': continue
        label = f"{d['family']}-{d['motion']}-{d['dir']}-{d['height']}-g{d['g']}-d{d['D']}"
        k = int(d['firstErr'].split(':')[0][1:]); n = k + 1
        fr = ns['read_bsol'](f'{root}/ol-{t}/{label}.bsol')
        def mv(m):
            p, q = fr[m][3], fr[m - 1][3]
            (x0, y0), (x1, y1) = fr[m - 1][1], fr[m][1]
            mp = (sum(x for x, _ in p) / len(p), sum(y for _, y in p) / len(p)); mq = (sum(x for x, _ in q) / len(q), sum(y for _, y in q) / len(q))
            return (math.hypot(x1 - x0, y1 - y0) * 1000, math.hypot(mp[0] - mq[0], mp[1] - mq[1]) * 1000,
                    max(math.hypot(s[0] - u[0], s[1] - u[1]) for s, u in zip(p, q)) * 1000)
        rec = mv(n); rest = [mv(m) for m in range(n + 1, n + 31) if m in fr]
        print(f"{label:30s} recovered frame c {rec[0]:5.1f} vmean {rec[1]:5.1f} vmax {rec[2]:5.1f} | next 30 max c {max(x[0] for x in rest):5.1f} vmean {max(x[1] for x in rest):5.1f} vmax {max(x[2] for x in rest):5.1f}")
