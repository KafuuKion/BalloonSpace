"""crossings.py <file.bsol> [--from F --to T]: per frame, outline self-crossings (each loop) with ring distance.
Prints per phase: frames with local (<=12) / remote (>12) crossings, and the remote list for listed frames."""
import struct, sys
path = sys.argv[1]
lo = int(sys.argv[sys.argv.index('--from')+1]) if '--from' in sys.argv else None
hi = int(sys.argv[sys.argv.index('--to')+1]) if '--to' in sys.argv else None
d = open(path,'rb').read()
o = 8
def i32():
    global o; v = struct.unpack_from('<i', d, o)[0]; o += 4; return v
def f64():
    global o; v = struct.unpack_from('<d', d, o)[0]; o += 8; return v
def f32():
    global o; v = struct.unpack_from('<f', d, o)[0]; o += 4; return v
exact = i32(); nz = [i32() for _ in range(i32())]
def cross(ax,ay,bx,by): return ax*by-ay*bx
def inter(a,b,c,dd):
    if max(a[0],b[0]) < min(c[0],dd[0]) or max(c[0],dd[0]) < min(a[0],b[0]) or max(a[1],b[1]) < min(c[1],dd[1]) or max(c[1],dd[1]) < min(a[1],b[1]): return False
    abx,aby=b[0]-a[0],b[1]-a[1]; cdx,cdy=dd[0]-c[0],dd[1]-c[1]
    u=cross(abx,aby,c[0]-a[0],c[1]-a[1]); v=cross(abx,aby,dd[0]-a[0],dd[1]-a[1])
    s=cross(cdx,cdy,a[0]-c[0],a[1]-c[1]); t=cross(cdx,cdy,b[0]-c[0],b[1]-c[1])
    return ((u<0<v) or (v<0<u)) and ((s<0<t) or (t<0<s))
stats = {}
while o + 4 <= len(d):
    assert d[o:o+4] == b'FRM1'; o += 4
    n = i32(); t = f64(); pl = i32(); phase = d[o:o+pl].decode(); o += pl; fill = f32()
    for _ in range(i32()): [f64() for _ in range(5)]
    for _ in range(i32()): i32(); i32()
    ls = [i32() for _ in range(i32())]
    pts = [(f32(), f32()) for _ in range(sum(ls))]
    rs = [i32() for _ in range(i32())]
    for _ in range(sum(rs)): f32(); f32()
    start = 0; loc = []; rem = []
    for L in ls:
        ids = list(range(start, start+L))
        for i in range(L):
            a, b = pts[ids[i]], pts[ids[(i+1)%L]]
            for j in range(i+2, L):
                if i == 0 and j == L-1: continue
                if inter(a, b, pts[ids[j]], pts[ids[(j+1)%L]]):
                    r = min(j-i, L-(j-i))
                    (loc if r <= 12 else rem).append(f"{ids[i]}-{ids[(i+1)%L]}x{ids[j]}-{ids[(j+1)%L]} r{r}")
        start += L
    s = stats.setdefault(phase, [0,0,0])
    s[0] += 1; s[1] += bool(loc); s[2] += bool(rem)
    if (lo is not None and lo <= n <= hi) or (lo is None and rem):
        print(n, phase, f"fill {fill:.3f}", "remote:", rem, "local:", loc)
for ph, s in stats.items(): print(f"{ph}: {s[0]} frames, {s[1]} with local, {s[2]} with remote crossings")
