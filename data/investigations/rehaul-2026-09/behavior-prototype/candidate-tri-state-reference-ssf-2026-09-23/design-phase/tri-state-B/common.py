import json, numpy as np
ROOT="~/Documents/Dev/BalloonSpace/Resources/meshes/"
def cross2(u,v): return u[...,0]*v[...,1]-u[...,1]*v[...,0]
def load(sh):
    d=json.load(open(ROOT+sh+".balloonmesh"))
    n=d['vertexCount']
    kf={k:np.array([[p['x'],p['y']] for p in d['keyframes'][k]]) for k in ('deflated','standard','max')}
    Wl=d['interior']['meanValueWeights']; m=len(Wl)
    W=np.zeros((m,n))
    for i,w in enumerate(Wl): W[i,w['indices']]=w['weights']
    tris=np.array(d['interior']['triangles'])
    noz=[t for t in d['throats'] if t['isNozzle']][0]
    root=(noz['vertexIDs'][0],noz['vertexIDs'][-1])
    return dict(d=d,n=n,kf=kf,W=W,tris=tris,loops=d['loops'],root=root,lip=tuple(d['nozzle']['lips']),knot=tuple(d['nozzle']['knot']),nozv=d['nozzle']['vertices'],axis=np.array([d['nozzle']['axis']['x'],d['nozzle']['axis']['y']]))
def mat(W,b): return np.vstack([b,W@b])
def tri_area(X,tris):
    return 0.5*cross2(X[tris[:,1]]-X[tris[:,0]],X[tris[:,2]]-X[tris[:,0]])
def loop_area(P,L):
    q=P[L['start']:L['start']+L['count']]; return 0.5*np.sum(q[:,0]*np.roll(q[:,1],-1)-np.roll(q[:,0],-1)*q[:,1])
def chord_min(Xa,Xb,tris):
    i0,i1,i2=tris.T
    e1=Xa[i1]-Xa[i0]; e2=Xa[i2]-Xa[i0]
    d0=Xb[i0]-Xa[i0]; de1=Xb[i1]-Xa[i1]-d0; de2=Xb[i2]-Xa[i2]-d0
    a=cross2(e1,e2); b=cross2(de1,e2)+cross2(e1,de2); c=cross2(de1,de2)
    m=np.minimum(a,a+b+c)
    with np.errstate(divide='ignore',invalid='ignore'):
        v=-b/(2*c)
    inside=(c>0)&(v>0)&(v<1)
    m=np.where(inside,np.minimum(m,a+b*v+c*v*v),m)
    return 0.5*m
def edges_of(loops):
    E=[]
    for L in loops:
        s,c=L['start'],L['count']
        for k in range(c): E.append((s+k,s+(k+1)%c))
    return np.array(E)
def seg_dist_all(P,E,skip_adj=True):
    """min distance between non-adjacent boundary edges + crossing count (vectorized)"""
    A=P[E[:,0]];B=P[E[:,1]]
    ne=len(E); best=np.inf; cross=0
    for i in range(ne):
        a,b=E[i]; j=np.arange(i+1,ne)
        c=E[j,0]; d=E[j,1]
        ok=(c!=a)&(c!=b)&(d!=a)&(d!=b); j=j[ok]
        if len(j)==0: continue
        C=A[j];D=B[j];pa=A[i];pb=B[i]
        d1=cross2(D-C,pa-C); d2=cross2(D-C,pb-C); d3=cross2(np.broadcast_to(pb-pa,C.shape),C-pa); d4=cross2(np.broadcast_to(pb-pa,C.shape),D-pa)
        cr=(d1*d2<0)&(d3*d4<0); cross+=int(cr.sum())
        def pt_seg(p,a,b):
            ab=b-a; t=np.clip(np.sum((p-a)*ab,-1)/np.maximum(np.sum(ab*ab,-1),1e-30),0,1); return np.linalg.norm(p-(a+t[...,None]*ab),axis=-1)
        g=np.minimum.reduce([pt_seg(pa[None],C,D),pt_seg(pb[None],C,D),pt_seg(C,pa[None],pb[None]),pt_seg(D,pa[None],pb[None])])
        g=np.where(cr,0,g); best=min(best,g.min())
    return best,cross
