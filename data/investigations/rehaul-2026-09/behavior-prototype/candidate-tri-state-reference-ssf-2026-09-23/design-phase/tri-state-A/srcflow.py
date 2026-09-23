# Candidate A: divergence-prescribed source flow (max branch) + triangular neck-frame map (deflated branch)
import json, numpy as np
ROOT="~/Documents/Dev/BalloonSpace/Resources/meshes/"
LSTD=4.354285714285713; LMAX=5.805714285714285
RHO_A=(0.985*LMAX/LSTD)**2          # global max/normal net-area target (no per-shape override)
RHO_H=0.72                          # global hole area ratio max/normal (linear 0.85)
SIG_B=1.0/LSTD; SIG_N=0.98          # deflated body / neck similarity scales
BETA_J=1.5                          # junction: lateral half-width >= BETA_J * root half-width

def S(t): t=np.clip(t,0,1); return t*t*(3-2*t)
def cross2(u,v): return u[...,0]*v[...,1]-u[...,1]*v[...,0]
def sarea(Q): x,y=Q[:,0],Q[:,1]; return 0.5*np.sum(x*np.roll(y,-1)-np.roll(x,-1)*y)

def load(sh):
    d=json.load(open(ROOT+sh+".balloonmesh"))
    kf={k:np.array([[p['x'],p['y']] for p in d['keyframes'][k]]) for k in ('deflated','standard','max')}
    W=d['interior']['meanValueWeights']; nb=d['vertexCount']
    rows=[];cols=[];vals=[]
    Wm=np.zeros((len(W),nb))
    for i,m in enumerate(W): Wm[i,m['indices']]=m['weights']
    tris=np.array(d['interior']['triangles'])
    noz=[t for t in d['throats'] if t['isNozzle']][0]
    info=dict(sh=sh,d=d,nb=nb,loops=d['loops'],Wm=Wm,tris=tris,
              root=(noz['vertexIDs'][0],noz['vertexIDs'][-1]),lip=tuple(d['nozzle']['lips']),knot=tuple(d['nozzle']['knot']),
              axis=np.array([d['nozzle']['axis']['x'],d['nozzle']['axis']['y']]))
    info['kf']=kf
    info['mat']={k:np.vstack([v,Wm@v]) for k,v in kf.items()}
    return info

# ---------- hole Newtonian field: grad of (f/2pi) * int_H log|x-y| dy  = -(f/2pi) * sum_edges n_e * int_e log|x-y| ds
def seg_logint(X,A,B):
    # X:(N,2) A,B:(E,2) -> (N,E) int_0^L log|x-(A+t d)| dt
    d=B-A; L=np.linalg.norm(d,axis=1); dh=d/L[:,None]
    R=X[:,None,:]-A[None,:,:]
    al=np.einsum('nek,ek->ne',R,dh); be=np.abs(cross2(dh[None,:,:],R))
    def F(t):
        z=t-al; r2=z*z+be*be
        with np.errstate(divide='ignore',invalid='ignore'):
            lg=np.where(r2>0,0.5*np.log(np.where(r2>0,r2,1.0)),0.0)
            at=np.where(be>0,be*np.arctan2(z,np.where(be>0,be,1.0)),0.0)
        return z*lg - z + at
    return F(L[None,:])-F(np.zeros_like(L)[None,:])

def hole_velocity(X,H,f):
    # H: hole ring polygon (M,2) (any orientation). density f on hole interior.
    A=H; B=np.roll(H,-1,axis=0); d=B-A
    sgn=np.sign(sarea(H))            # ccw -> outward normal = (dy,-dx)
    n=np.stack([d[:,1],-d[:,0]],1)*sgn; n=n/np.linalg.norm(n,axis=1)[:,None]
    I=seg_logint(X,A,B)              # (N,E)
    # grad_x int_H log|x-y|dy = int_H (x-y)/|x-y|^2 dy = -oint log|x-y| n ds ; velocity = grad(potential), potential=(f/2pi) int log
    return -(f/(2*np.pi))*(I@n)

class MaxFlow:
    def __init__(s,I,kappa):
        s.I=I; s.kappa=kappa; nb=I['nb']
        M0=I['mat']['standard']
        # material centroid via triangles
        T=I['tris']; a=M0[T[:,0]];b=M0[T[:,1]];c=M0[T[:,2]]; ar=0.5*cross2(b-a,c-a)
        s.c=((a+b+c)/3*ar[:,None]).sum(0)/ar.sum()
        s.holes=[(L['start'],L['count']) for L in I['loops'] if L['kind']=='hole']
        kl=list(I['knot'])+list(I['lip']); ax=I['axis']; pp=np.array([-ax[1],ax[0]])
        s.ax=ax; s.pp=pp
        k0=M0[kl].mean(0); s.k_index_set=kl
        u_k=min((M0[kl]-k0)@ax); u_r=max((M0[list(I['root'])]-k0)@ax)
        s.u_k=u_k; s.u_r=u_r; s.hwk=np.max(np.abs((M0[kl]-k0)@pp))
        s.ok_knot = u_k>u_r
    def vbody(s,X,Pcur):
        v=0.5*(X-s.c)
        for st,cn in s.holes:
            v=v+hole_velocity(X,Pcur[st:st+cn],-(1.0+s.kappa))
        return v
    def vel(s,Xall,kc):
        X=np.vstack([Xall,kc[None,:]])
        V=s.vbody(X,Xall); vk=V[-1]; V=V[:-1]
        rel=Xall-kc; u=rel@s.ax; w=np.abs(rel@s.pp)
        chi=S((u-s.u_r)/(s.u_k-s.u_r))*(1-S((w-1.5*s.hwk)/(1.5*s.hwk)))
        return V+chi[:,None]*(vk-V), vk
    def run(s,smax,nsteps=240,nsave=16):
        X=s.I['mat']['standard'].copy(); kc=X[s.k_index_set].mean(0)
        h=smax/nsteps; out=[X.copy()]; ss=[0.0]
        for i in range(nsteps):
            k1,q1=s.vel(X,kc); k2,q2=s.vel(X+0.5*h*k1,kc+0.5*h*q1); k3,q3=s.vel(X+0.5*h*k2,kc+0.5*h*q2); k4,q4=s.vel(X+h*k3,kc+h*q3)
            X=X+h/6*(k1+2*k2+2*k3+k4); kc=kc+h/6*(q1+2*q2+2*q3+q4)
            if (i+1)%(nsteps//nsave)==0: out.append(X.copy()); ss.append((i+1)*h)
        return np.array(ss),out

class DeflMap:
    def __init__(s,I):
        s.I=I; nb=I['nb']; n=I['loops'][0]['count']; P=I['kf']['standard']
        ax=I['axis']; pp=np.array([-ax[1],ax[0]]); s.ax=ax; s.pp=pp
        O=(P[I['lip'][0]]+P[I['lip'][1]])/2; s.O=O
        u=(P[:n]-O)@ax; w=(P[:n]-O)@pp
        r0,r1=I['root']; hwr=0.5*np.linalg.norm(P[r0]-P[r1])
        # walk from each root vertex away from nozzle along outer ring
        chains=[]; uJs=[]
        for start,step in ((r0,-1),(r1,+1)):
            j=start; ch=[]
            for _ in range(n//4):
                j=(j+step)%n
                if abs(w[j])>=BETA_J*hwr: uJs.append(u[j]); break
                ch.append(j)
            chains.append(ch)
        s.uJ=max(uJs); nozz=list(I['d']['nozzle']['vertices'])
        neckv=nozz+chains[0]+chains[1]
        s.a1=np.max(np.abs(w[neckv])); s.a2=2*s.a1; s.Lb=3*2*hwr
        s.hwr=hwr; s.neckv=neckv
    def t(s,u): return S((u-(s.uJ-s.Lb))/s.Lb)
    def g(s,r,sb,sn):
        # g(r)=int_0^r [sn+(sb-sn)S((rho-a1)/(a2-a1))] drho ; closed form of int S
        a1,a2=s.a1,s.a2; D=a2-a1
        def intS(x):   # int_0^x S((rho-a1)/D) drho
            z=np.clip((x-a1)/D,0,1); return D*(z**3-z**4/2) + np.maximum(x-a2,0)
        return sn*r+(sb-sn)*intS(r)
    def h(s,u,sb,sn):
        # h'(u)=sb+(sn-sb)t(u); h(0)=0 ; u>=uJ -> sn
        lo=s.uJ-s.Lb; D=s.Lb
        def intT(x):  # int_lo^x t
            z=np.clip((x-lo)/D,0,1); return D*(z**3-z**4/2)+np.maximum(x-s.uJ,0)
        H=lambda x: sb*x+(sn-sb)*intT(x)
        return H(u)-H(0.0)
    def apply(s,X,tau):
        sb=SIG_B**(1-tau); sn=SIG_N**(1-tau)
        R=X-s.O; u=R@s.ax; w=R@s.pp; t=s.t(u)
        G=np.sign(w)*((1-t)*sb*np.abs(w)+t*s.g(np.abs(w),sb,sn))
        return s.O+s.h(u,sb,sn)[:,None]*s.ax+G[:,None]*s.pp
