# bsol.py: read BSOL1 dumps; helpers for self-intersection checks
import struct, sys
def read(path):
    d = open(path,'rb').read(); o = 8
    def i32():
        nonlocal o; v = struct.unpack_from('<i', d, o)[0]; o += 4; return v
    def f64():
        nonlocal o; v = struct.unpack_from('<d', d, o)[0]; o += 8; return v
    def f32():
        nonlocal o; v = struct.unpack_from('<f', d, o)[0]; o += 4; return v
    exact = i32() != 0
    nz = [i32() for _ in range(i32())]
    frames = []
    while o + 4 <= len(d):
        assert d[o:o+4] == b'FRM1'; o += 4
        n = i32(); t = f64(); pl = i32(); ph = d[o:o+pl].decode(); o += pl
        fill = f32()
        ws = [(f64(),f64(),f64(),f64(),f64()) for _ in range(i32())]
        cs = [(i32(),i32()) for _ in range(i32())]
        ls = [i32() for _ in range(i32())]
        pts = [(f32(), f32()) for _ in range(sum(ls))]
        rs = [i32() for _ in range(i32())]
        rp = [(f32(), f32()) for _ in range(sum(rs))]
        frames.append(dict(n=n,t=t,phase=ph,fill=fill,ws=ws,cs=cs,ls=ls,pts=pts,rs=rs,rp=rp))
    return exact, nz, frames
def segx(a,b,c,d):
    def cr(o,p,q): return (p[0]-o[0])*(q[1]-o[1])-(p[1]-o[1])*(q[0]-o[0])
    d1=cr(c,d,a); d2=cr(c,d,b); d3=cr(a,b,c); d4=cr(a,b,d)
    return (d1>0)!=(d2>0) and (d3>0)!=(d4>0) and d1!=0 and d2!=0 and d3!=0 and d4!=0
def selfx(p):
    n=len(p); out=[]
    for i in range(n):
        a,b=p[i],p[(i+1)%n]
        for j in range(i+2,n):
            if i==0 and j==n-1: continue
            if segx(a,b,p[j],p[(j+1)%n]): out.append((i,j))
    return out
if __name__=='__main__':
    path=sys.argv[1]; fr=[int(x) for x in sys.argv[2:]]
    ex,nz,F=read(path)
    for f in F:
        if fr and f['n'] not in fr: continue
        p=f['pts'][:f['ls'][0]]
        xs=selfx(p)
        rx=None
        if f['rs']:
            rx=selfx(f['rp'][:f['rs'][0]])
        print(f['n'], f['phase'], 'phys', xs[:12], 'n=%d'%len(xs), 'drawn', (rx[:6] if rx is not None else '-'), ('n=%d'%len(rx) if rx is not None else ''))
