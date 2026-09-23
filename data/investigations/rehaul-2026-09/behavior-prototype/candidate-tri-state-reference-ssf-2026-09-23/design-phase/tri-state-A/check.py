import numpy as np, json, sys
from srcflow import *
def tri_areas(X,T): a=X[T[:,0]];b=X[T[:,1]];c=X[T[:,2]]; return 0.5*cross2(b-a,c-a)
def seg_min(Xf,Xt,T):
    e1=Xf[T[:,1]]-Xf[T[:,0]]; e2=Xf[T[:,2]]-Xf[T[:,0]]
    d0=Xt[T[:,0]]-Xf[T[:,0]]; de1=Xt[T[:,1]]-Xf[T[:,1]]-d0; de2=Xt[T[:,2]]-Xf[T[:,2]]-d0
    a=cross2(e1,e2); b=cross2(de1,e2)+cross2(e1,de2); c=cross2(de1,de2)
    m=np.minimum(a,a+b+c); v=np.where(c>0,-b/(2*np.where(c>0,c,1)),-1.0)
    inside=(v>0)&(v<1); m=np.where(inside,np.minimum(m,a+b*v+c*v*v),m)
    return 0.5*m
def seg_cross(a,b,c,d):
    d1=cross2(d-c,a-c); d2=cross2(d-c,b-c); d3=cross2(b-a,c-a); d4=cross2(b-a,d-a)
    return (d1*d2<0)&(d3*d4<0)
def boundary_check(P,loops,minsep=5):
    E=[]
    for L in loops:
        st,cn=L['start'],L['count']
        for k in range(cn): E.append((st+k,st+(k+1)%cn,L['start'],cn,k))
    E=np.array(E); A=P[E[:,0]];B=P[E[:,1]]
    ncross=0; gmin=np.inf
    for i in range(len(E)):
        a,b=A[i],B[i]
        same=(E[:,2]==E[i,2]); sep=np.minimum((E[:,4]-E[i,4])%E[:,3],(E[i,4]-E[:,4])%E[:,3])
        mask=np.arange(len(E))>i; mask&=~(same&(sep<1+ (0)))
        adj=(E[:,0]==E[i,0])|(E[:,1]==E[i,0])|(E[:,0]==E[i,1])|(E[:,1]==E[i,1]); mask&=~adj
        cr=seg_cross(a[None],b[None],A,B)&mask; ncross+=int(cr.sum())
        m2=mask&~(same&(sep<minsep))
        if m2.any():
            C=A[m2];D=B[m2]
            def sp(p,a_,b_):
                ab=b_-a_; t=np.clip(np.einsum('ij,ij->i',p-a_,ab)/np.maximum(np.einsum('ij,ij->i',ab,ab),1e-30),0,1); return np.linalg.norm(p-(a_+t[:,None]*ab),axis=1)
            g=np.minimum.reduce([sp(np.broadcast_to(a,C.shape),C,D),sp(np.broadcast_to(b,C.shape),C,D),sp(C,np.broadcast_to(a,C.shape),np.broadcast_to(b,C.shape)),sp(D,np.broadcast_to(a,C.shape),np.broadcast_to(b,C.shape))])
            g=np.where(cr[m2],0,g); gmin=min(gmin,g.min())
    return ncross,gmin
def simfit(A,B):
    ca,cb=A.mean(0),B.mean(0); a=A-ca; b=B-cb
    H=a.T@b; U,Sv,Vt=np.linalg.svd(H); D=np.diag([1,np.sign(np.linalg.det(Vt.T@U.T))]); R=Vt.T@D@U.T
    s=np.trace(np.diag(Sv)@D)/np.sum(a*a); r=b-(s*(R@a.T)).T
    return s,np.sqrt(np.mean(np.sum(r*r,1))),np.max(np.linalg.norm(r,axis=1))
def areas(P,loops):
    o=abs(sarea(P[loops[0]['start']:loops[0]['start']+loops[0]['count']]))
    h=sum(abs(sarea(P[L['start']:L['start']+L['count']])) for L in loops[1:])
    return o,h,o-h
def nozzle(P,I):
    r,l,k=I['root'],I['lip'],I['knot']
    rm=(P[r[0]]+P[r[1]])/2; lm=(P[l[0]]+P[l[1]])/2
    return dict(root=np.linalg.norm(P[r[0]]-P[r[1]]),lip=np.linalg.norm(P[l[0]]-P[l[1]]),knot=np.linalg.norm(P[k[0]]-P[k[1]]),axial=np.linalg.norm(lm-rm))
