import numpy as np
from common import cross2
def loop_area_grad(P,idx):
    q=P[idx]; nx=np.roll(q,-1,0); pv=np.roll(q,1,0)
    A=0.5*np.sum(q[:,0]*nx[:,1]-nx[:,0]*q[:,1])
    g=np.zeros_like(P); g[idx,0]=0.5*(nx[:,1]-pv[:,1]); g[idx,1]=0.5*(pv[:,0]-nx[:,0])
    return A,g
class Author:
    """Symmetric-Dirichlet authoring solve on the normal material mesh, DOF = boundary (interior slaved by S)."""
    def __init__(s,XN,tris,S,nb,pinned,loops_idx):
        s.XN=XN; s.tris=tris; s.S=S; s.nb=nb; s.pinned=np.array(pinned,int)
        i0,i1,i2=tris.T
        Dm=np.stack([XN[i1]-XN[i0],XN[i2]-XN[i0]],-1)  # (T,2,2) columns
        s.Dminv=np.linalg.inv(Dm); s.A0=0.5*np.abs(np.linalg.det(Dm)); s.Atot=s.A0.sum()
        s.loops_idx=loops_idx
        s.free=np.setdiff1d(np.arange(nb),s.pinned)
    def X(s,b): return s.S@b
    def energy(s,b,ell,terms,grad=True):
        X=s.X(b); i0,i1,i2=s.tris.T
        Ds=np.stack([X[i1]-X[i0],X[i2]-X[i0]],-1)
        F=Ds@s.Dminv; al=np.exp(ell)[:,None,None]; f=F/al
        J=f[:,0,0]*f[:,1,1]-f[:,0,1]*f[:,1,0]
        if np.any(J<=0): return np.inf,None
        n2=np.sum(f*f,(1,2))
        E=np.sum(s.A0*(n2+n2/J**2-4))/s.Atot
        g=None
        if grad:
            cof=np.stack([np.stack([f[:,1,1],-f[:,1,0]],-1),np.stack([-f[:,0,1],f[:,0,0]],-1)],-2)
            dEf=(s.A0/s.Atot)[:,None,None]*(2*f+2*f/(J**2)[:,None,None]-2*(n2/J**3)[:,None,None]*cof)
            dF=dEf/al; dDs=dF@np.transpose(s.Dminv,(0,2,1))
            gX=np.zeros_like(X)
            np.add.at(gX,i1,dDs[:,:,0]); np.add.at(gX,i2,dDs[:,:,1]); np.add.at(gX,i0,-dDs[:,:,0]-dDs[:,:,1])
            g=s.S.T@gX
        for (idxs,sign,target,w) in terms:   # area penalty on signed sum of loops
            A=0;gA=np.zeros_like(b)
            for idx,sg in zip(idxs,sign):
                a,ga=loop_area_grad(b,idx); A+=sg*a; gA+=sg*ga
            r=A/target-1; E+=w*r*r
            if grad: g=g+w*2*r/target*gA
        for (idx,Y,scale,w) in getattr(s,'shape_terms',[]):   # fixed-scale shape target, free rigid motion
            Xl=b[idx]; cx=Xl.mean(0); cy=Y.mean(0); a=Y-cy; q=Xl-cx
            H=a.T@q; U,Sg,Vt=np.linalg.svd(H); D=np.diag([1,np.sign(np.linalg.det(Vt.T@U.T))]); R=Vt.T@D@U.T
            r=q-scale*(R@a.T).T; nrm=w/(len(idx)*np.mean(np.sum(a*a,1)))
            E+=nrm*np.sum(r*r)
            if grad: g[idx]+=2*nrm*r
        if grad: g[s.pinned]=0
        return E,g
    def maxstep(s,b,p):
        X=s.X(b); D=s.X(p); i0,i1,i2=s.tris.T
        e1=X[i1]-X[i0]; e2=X[i2]-X[i0]; d1=D[i1]-D[i0]; d2=D[i2]-D[i0]
        a=cross2(e1,e2); bb=cross2(d1,e2)+cross2(e1,d2); c=cross2(d1,d2)
        t=np.full(len(a),np.inf)
        disc=bb*bb-4*a*c
        with np.errstate(all='ignore'):
            lin=np.abs(c)<1e-14*np.maximum(np.abs(a),1e-30)
            tl=np.where(lin&(bb<0),-a/bb,np.inf)
            sq=np.sqrt(np.maximum(disc,0))
            r1=(-bb-sq)/(2*c); r2=(-bb+sq)/(2*c)
            r1=np.where((disc>=0)&(r1>0),r1,np.inf); r2=np.where((disc>=0)&(r2>0),r2,np.inf)
            tq=np.minimum(r1,r2)
        t=np.where(lin,tl,tq)
        return t.min()
    def solve(s,b0,ell,terms,iters=400,tol=1e-9,m=12):
        b=b0.copy(); E,g=s.energy(b,ell,terms); S_=[];Y_=[]
        for it in range(iters):
            gf=g.ravel()
            if np.linalg.norm(gf)<tol: break
            q=gf.copy(); al=[]
            for sv,yv in reversed(list(zip(S_,Y_))):
                r=1/np.dot(yv,sv); a_=r*np.dot(sv,q); al.append((a_,r,sv,yv)); q-=a_*yv
            if Y_: q*=np.dot(S_[-1],Y_[-1])/np.dot(Y_[-1],Y_[-1])
            for a_,r,sv,yv in reversed(al):
                bt=r*np.dot(yv,q); q+=(a_-bt)*sv
            p=-q.reshape(b.shape); p[s.pinned]=0
            if np.dot(p.ravel(),gf)>=0: p=-g; S_=[];Y_=[]
            tmax=s.maxstep(b,p); t=min(1.0,0.9*tmax)
            ok=False
            for _ in range(40):
                bn=b+t*p; En,gn=s.energy(bn,ell,terms)
                if En<=E+1e-4*t*np.dot(p.ravel(),gf): ok=True;break
                t*=0.5
            if not ok: break
            sv=(bn-b).ravel(); yv=(gn-g).ravel()
            if np.dot(sv,yv)>1e-16: S_.append(sv);Y_.append(yv)
            if len(S_)>m: S_.pop(0);Y_.pop(0)
            if abs(E-En)<1e-13*max(1,abs(E)) : b,E,g=bn,En,gn; break
            b,E,g=bn,En,gn
        s.last_grad=float(np.linalg.norm(g)); return b,E,it
