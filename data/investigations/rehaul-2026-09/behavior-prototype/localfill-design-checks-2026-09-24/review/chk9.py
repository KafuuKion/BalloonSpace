from chk7 import mh_vec, mk, ramp, fillnorm, np, ls
FV=0.3024
def respond(sh,Lam,a0,cp,cm,mh,lo,hi):
    P0=sh.P(a0); L=Lam[:,None]
    up=L>P0+cp; dn=L<P0-cm
    tgt=np.where(up,L-cp,np.where(dn,L+cm,0))
    l2=np.where(up,a0,lo); h2=np.where(dn,a0,hi)
    l2=np.minimum(l2,h2)
    for _ in range(46):
        m=0.5*(l2+h2); f=sh.P(m)+(m-a0)/mh-tgt
        l2=np.where(f<0,m,l2); h2=np.where(f>=0,m,h2)
    return np.clip(np.where(up|dn,0.5*(l2+h2),a0),lo,hi)
def step(sh,a0,A,cp,cm,mh,lo,hi):
    a,b=-5.,40.
    for _ in range(5):
        Ls=np.linspace(a,b,33); tot=respond(sh,Ls,a0,cp,cm,mh,lo,hi).sum(1)
        i=min(max(np.searchsorted(tot,A),1),32); a,b=Ls[i-1],Ls[i]
    L=np.array([0.5*(a+b)]); return respond(sh,L,a0,cp,cm,mh,lo,hi)[0],L[0]
def trapped(sh,a,srcreg):
    op=fillnorm(sh,a)>=FV; adj={i:[] for i in range(sh.K)}
    for i,j,_ in sh.edges: adj[i].append(j); adj[j].append(i)
    seen={srcreg}; st=[srcreg]
    while st:
        u=st.pop()
        for v in adj[u]:
            if v not in seen and op[v]: seen.add(v); st.append(v)
    return np.array([op[k] and k not in seen for k in range(sh.K)])
def run(sh,src,sched,a,h=1/240,tau0=0.002,Pi=0.06,log=24,label=""):
    mh=mh_vec(sh,h); prevT=None; tog=0; Lmax=-9
    for it,(A,mode) in enumerate(sched):
        lg=ls*np.sqrt(A/sh.A.sum()); Fg=0.5*(lg-1)/(ls-1) if lg<=ls else 0.5
        tt=np.clip((Fg-0.4)/0.1,0,1); PiE=Pi*(1-tt*tt*(3-2*tt))
        D=sh.dist(src,a); prem=(PiE if mode=='in' else Pi)*D/(D+sh.Dhalf)+tau0
        lo=sh.Adef*0.999; hi=sh.Amax.copy(); T=trapped(sh,a,src[0])
        if mode=='in': cp,cm=prem,np.full(sh.K,tau0)
        else:
            cp,cm=np.full(sh.K,tau0),prem; hi=np.where(fillnorm(sh,a)<FV,np.minimum(hi,a),hi)
        hi=np.where(T,np.minimum(hi,a),hi)
        if prevT is not None and (T!=prevT).any(): tog+=1
        prevT=T
        a,L=step(sh,a,A,cp,cm,mh,lo,hi); Lmax=max(Lmax,L)
        if it%log==0 or it==len(sched)-1: print(label,"%5.2f A=%.3f L=%.3f"%(it*h,A/sh.A.sum(),L),np.round(fillnorm(sh,a),3),T.astype(int))
    print(label,"trapped-set toggles:",tog,"Lambda max",round(Lmax,3)); return a
sh,noz=mk('notes')
a=run(sh,noz,ramp(sh,0.75,6),sh.Adef.copy(),log=10**9,label="inf")
A0=a.sum(); n=int(8*240); A1=0.20*sh.A.sum()
a=run(sh,noz,[(A0+(A1-A0)*(i+1)/n,'out') for i in range(n)],a,log=240,label="vent")
A0=a.sum(); n=int(3*240); A1=0.60*sh.A.sum()
a=run(sh,noz,[(A0+(A1-A0)*(i+1)/n,'in') for i in range(n)],a,log=12,label="re-in")
