import math, numpy as np
from load import load
def seg_dist(p,a,b):
    ax,ay=a;bx,by=b;px,py=p;dx,dy=bx-ax,by-ay
    t=max(0,min(1,((px-ax)*dx+(py-ay)*dy)/(dx*dx+dy*dy+1e-30)))
    return math.hypot(px-ax-t*dx,py-ay-t*dy)
def build(name):
    d,kf=load(name); nb=d['vertexCount']
    T=[tuple(t) for t in d['interior']['triangles']]
    S=kf['standard']
    C=np.array([[(S[a][0]+S[b][0]+S[c][0])/3,(S[a][1]+S[b][1]+S[c][1])/3] for a,b,c in T])
    B=[S[i] for i in range(nb)]
    r=np.array([min(seg_dist(tuple(c),B[i],B[(i+1)%nb]) for i in range(nb)) for c in C])
    # local width: largest inscribed disc (centered at a centroid) containing this centroid
    D2=((C[:,None,:]-C[None,:,:])**2).sum(-1)**0.5
    W=np.array([max(r[s] for s in range(len(C)) if D2[s,t]<=r[s]) for t in range(len(C))])
    edges={}
    for ti,(a,b,c) in enumerate(T):
        for e in [(a,b),(b,c),(c,a)]:
            edges.setdefault(tuple(sorted(e)),[]).append(ti)
    adj=[[] for _ in T]
    for e,ts in edges.items():
        if len(ts)==2: adj[ts[0]].append(ts[1]); adj[ts[1]].append(ts[0])
    for a in adj: a.sort()
    return dict(d=d,kf=kf,T=T,C=C,W=W,adj=adj,nb=nb)
def ascii(G,vals,W=64,H=30,chars=' .:-=+*#%@'):
    C=G['C'];x0,x1=C[:,0].min(),C[:,0].max();y0,y1=C[:,1].min(),C[:,1].max()
    g=[[' ']*W for _ in range(H)]
    for t,c in enumerate(C):
        col=int((c[0]-x0)/(x1-x0)*(W-1)); row=int((y1-c[1])/(y1-y0)*(H-1))
        v=vals[t]; g[row][col]=v if isinstance(v,str) else chars[min(len(chars)-1,max(0,int(v*(len(chars)-1)+0.5)))]
    return '\n'.join(''.join(r) for r in g)
if __name__=='__main__':
    for n in ['notes','bunny']:
        G=build(n); W=G['W']; print(n,'W min/max',W.min(),W.max(),'tri',len(W))
        print(ascii(G,W/W.max()))
