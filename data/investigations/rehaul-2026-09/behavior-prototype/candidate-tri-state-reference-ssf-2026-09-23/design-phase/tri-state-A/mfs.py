# Hole term variant: exterior-Neumann harmonic correction via method of fundamental solutions (sources inside hole)
import numpy as np
from srcflow import *
GAMMA=0.5; REG=1e-10
def pip(pt,poly):
    x,y=pt; inside=False; n=len(poly)
    for i in range(n):
        x1,y1=poly[i]; x2,y2=poly[(i+1)%n]
        if (y1>y)!=(y2>y) and x < (x2-x1)*(y-y1)/(y2-y1)+x1: inside=not inside
    return inside
def area_centroid(H):
    x,y=H[:,0],H[:,1]; x2,y2=np.roll(x,-1),np.roll(y,-1); cr=x*y2-x2*y; A=0.5*cr.sum()
    return np.array([((x+x2)*cr).sum(),((y+y2)*cr).sum()])/(6*A), abs(A)
def gradG(X,Y): R=X[:,None,:]-Y[None,:,:]; r2=np.sum(R*R,-1); return R/(2*np.pi*r2[...,None])  # (N,J,2)
class MFSHoles:
    def __init__(s,holes,kappa): s.holes=holes; s.kappa=kappa; s.fail=[]
    def solve(s,P):
        Ys=[];rows=[];g=[];cons=[]
        for st,cn in s.holes:
            H=P[st:st+cn]; c,A=area_centroid(H); Y=c+GAMMA*(H-c)
            for y in Y[::7]:
                if not pip(y,H): s.fail.append('source outside hole')
            Ys.append(Y)
        Yall=np.vstack(Ys); J=len(Yall)
        A_=[];b=[];C=np.zeros((len(s.holes),J));d=[]
        off=0
        for hi,(st,cn) in enumerate(s.holes):
            H=P[st:st+cn]; c,A=area_centroid(H); sg=np.sign(sarea(H))
            E=np.roll(H,-1,0)-H; ne=np.stack([E[:,1],-E[:,0]],1)*sg; ne/=np.linalg.norm(ne,axis=1)[:,None]   # outward from hole
            M=(H+np.roll(H,-1,0))/2; nv=ne+np.roll(ne,1,0); nv/=np.linalg.norm(nv,axis=1)[:,None]
            Xc=np.vstack([M,H]); Nc=np.vstack([ne,nv])
            w=np.sqrt(np.r_[np.linalg.norm(E,axis=1),0.5*(np.linalg.norm(E,axis=1)+np.roll(np.linalg.norm(E,axis=1),1))])
            Gm=np.einsum('njk,nk->nj',gradG(Xc,Yall),Nc)
            A_.append(Gm*w[:,None]); b.append(-((1+s.kappa)/2)*np.einsum('nk,nk->n',Xc-c,Nc)*w)
            C[hi,off:off+cn]=1; d.append(-(1+s.kappa)*A); off+=cn
        A_=np.vstack(A_); b=np.concatenate(b); d=np.array(d)
        K=np.block([[A_.T@A_+REG*np.trace(A_.T@A_)/J*np.eye(J),C.T],[C,np.zeros((len(d),len(d)))]])
        sol=np.linalg.solve(K,np.r_[A_.T@b,d]); q=sol[:J]
        s.resid=np.linalg.norm(A_@q-b)/np.linalg.norm(b)
        return Yall,q
    def vel(s,X,P):
        Y,q=s.solve(P); return np.einsum('njk,j->nk',gradG(X,Y),q)
class MaxFlowMFS(MaxFlow):
    def __init__(s,I,kappa):
        super().__init__(I,kappa); s.mfs=MFSHoles(s.holes,kappa); s.resids=[]
    def vbody(s,X,Pcur):
        v=0.5*(X-s.c)
        if s.holes: v=v+s.mfs.vel(X,Pcur); s.resids.append(s.mfs.resid)
        return v
