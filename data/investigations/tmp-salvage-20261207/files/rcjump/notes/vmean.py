import sys, math
src = open(sys.path[0] + '/jump.py').read().split('\ndef main')[0]
ns = {}; exec(src, ns)
# usage: vmean.py <bsol> <n0> <n1>: per frame area-centroid move / vertex-mean move / max vertex move (mm), area ratio,
# and self-crossing edge pairs of the physical loops
def crossings(pts, sizes):
    edges=[]; k=0
    for s in sizes:
        for i in range(s): edges.append((pts[k+i], pts[k+(i+1)%s], k+i, k+(i+1)%s))
        k+=s
    def o(a,b,c): return (b[0]-a[0])*(c[1]-a[1])-(b[1]-a[1])*(c[0]-a[0])
    n=0
    for i in range(len(edges)):
        a,b,ia,ib=edges[i]
        for j in range(i+1,len(edges)):
            c,d,ic,id_=edges[j]
            if len({ia,ib,ic,id_})<4: continue
            if o(a,b,c)*o(a,b,d)<0 and o(c,d,a)*o(c,d,b)<0: n+=1
    return n
fr = ns['read_bsol'](sys.argv[1]); a0 = fr[1][2]
for m in range(int(sys.argv[2]), int(sys.argv[3]) + 1):
    if m in fr and m - 1 in fr:
        p, q = fr[m][3], fr[m - 1][3]
        mx = lambda v: (sum(x for x, _ in v) / len(v), sum(y for _, y in v) / len(v))
        (a, b), (c, d) = mx(p), mx(q)
        (x0, y0), (x1, y1) = fr[m - 1][1], fr[m][1]
        v = max(math.hypot(s[0] - t[0], s[1] - t[1]) for s, t in zip(p, q)) * 1000
        print(f"{m}: area-centroid {math.hypot(x1-x0,y1-y0)*1000:.1f} vertex-mean {math.hypot(a-c,b-d)*1000:.1f} max-vertex {v:.1f} area {fr[m][2]/a0:.3f}")
