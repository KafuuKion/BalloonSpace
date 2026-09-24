from shapes import *
import numpy as np, front
np.set_printoptions(precision=3, suppress=True)
FV=0.3024  # valley, lambda-linear fill
def respond_box(sh,Lam,a0,cp,cm,mh,lo,hi):
    P0=sh.P(a0); up=Lam>P0+cp; dn=Lam<P0-cm
    tgt=np.where(up,Lam-cp,np.where(dn,Lam+cm,0))
    l2=np.where(up,a0,lo); h2=np.where(dn,a0,hi)
    for _ in range(60):
        m=0.5*(l2+h2); f=sh.P(m)+(m-a0)/mh-tgt
        l2=np.where(f<0,m,l2); h2=np.where(f>=0,m,h2)
    a=np.where(up|dn,0.5*(l2+h2),a0)
    return np.clip(a,lo,hi)
def step_box(sh,a0,Atot,cp,cm,mh,lo,hi):
    L0,L1=-5.,40.
    for _ in range(80):
        Lm=0.5*(L0+L1)
        if respond_box(sh,Lm,a0,cp,cm,mh,lo,hi).sum()<Atot: L0=Lm
        else: L1=Lm
    return respond_box(sh,0.5*(L0+L1),a0,cp,cm,mh,lo,hi),0.5*(L0+L1)
def isopen(sh,a): return fillnorm(sh,a)>=FV
def trapped(sh,a,srcreg):
    op=isopen(sh,a); K=sh.K
    adj={i:[] for i in range(K)}
    for i,j,_ in sh.edges: adj[i].append(j); adj[j].append(i)
    # reachable from source through open regions only (source region always counts)
    seen={srcreg}; st=[srcreg]
    while st:
        u=st.pop()
        for v in adj[u]:
            if v not in seen and op[v]: seen.add(v); st.append(v)
    return np.array([op[k] and (k not in seen) for k in range(K)])
def run(sh,src,sched,h=1/240,a=None,tau0=0.002,Pi=0.06,log=48):
    mh=front.mh_for(sh,1/120)*120*h
    a=sh.Adef.copy() if a is None else a.copy()
    toggles=0; prevT=None; out=[]
    for it,(A,mode) in enumerate(sched):
        lg=ls*np.sqrt(A/sh.A.sum()); Fg=0.5*(lg-1)/(ls-1) if lg<=ls else 0.5
        tt=np.clip((Fg-0.4)/0.1,0,1); PiE=Pi*(1-tt*tt*(3-2*tt))
        D=sh.dist(src,a); prem=PiE*D/(D+sh.Dhalf)+tau0
        lo=sh.Adef*0.999; hi=sh.Amax.copy()
        T=trapped(sh,a,src[0])
        if mode=='in': cp,cm=prem,np.full(sh.K,tau0)
        else:
            cp,cm=np.full(sh.K,tau0),prem
            hi=np.where(~isopen(sh,a),np.minimum(hi,a),hi)
        hi=np.where(T,np.minimum(hi,a),hi)
        if prevT is not None and (T!=prevT).any(): toggles+=1
        prevT=T
        a,Lam=step_box(sh,a,A,cp,cm,mh,lo,hi)
        if it%log==0 or it==len(sched)-1: out.append((it*h,A/sh.A.sum(),Lam,fillnorm(sh,a),T.astype(int)))
    return a,out,toggles
def show(o):
    for t,A,L,f,T in o: print("%6.2f %.3f %.3f"%(t,A,L),f,T)
sh=notes(); noz=(0,(-2,-4)); sh.Dhalf=float(np.median(sh.dist(noz,sh.Adef)))
