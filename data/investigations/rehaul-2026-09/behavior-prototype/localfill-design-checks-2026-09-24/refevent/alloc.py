import math, heapq, numpy as np
from geom import build, ascii
C1,C2,LM,MH=0.18e6,0.018e6,5.805714285714285,4.0
LS=4.354285714285713
NG=4001; FG=np.linspace(0,1,NG)
def lam(f): return np.sqrt(np.where(f<=0.5,1+(LS**2-1)*2*f,LS**2+(LM**2-LS**2)*(2*f-1)))
def pi_raw(f):
    l=lam(f); x=np.clip((l*l-1)/(LM*LM-1),0,0.999); H=1/(1-x**MH)
    return (C1+C2*l*l)*(1-l**-6)/l*H
PI=pi_raw(FG)/pi_raw(np.array([0.5]))[0]          # normalised 1.x LatexLaw sphere overpressure: bathtub, pi(0.5)=1
iv=int(np.argmin(np.where((FG>0.05)&(FG<0.5),PI,9))); FV=FG[iv]
FS=0.4
SB=np.where(FG<=FV,1.0,np.where(FG>=FS,0.0,0.5*(1+np.cos(np.pi*(FG-FV)/(FS-FV)))))
HA,HB=0.38,0.48
EEND=0.98  # entry threshold after release: below pi(0.5)=1 so every reachable zone is open at standard  # entry-barrier release window in global fill
def hrel(fg):
    u=min(max((fg-HA)/(HB-HA),0.0),1.0); return 1-u*u*(3-2*u)  # narrowness bump, 0 from f=0.5
class Model:
    def __init__(s,name,kappa=1.0,kcap=3.0,beta=0.02,q=2.0,gamma=0.02,eps=1.0,rho=2.0):
        G=build(name); s.G=G; s.name=name; kf=G['kf']; T=G['T']; s.T=T; nT=len(T); s.nT=nT
        P=[np.array(kf[k]) for k in ['deflated','standard','max']]
        tA=np.clip(FG*2,0,1)[:,None,None]; tB=np.clip(FG*2-1,0,1)[:,None,None]
        s.g=np.zeros((nT,NG))
        for ti,(a,b,c) in enumerate(T):
            X=[P[k][[a,b,c]] for k in range(3)]
            pos=np.where((FG<=0.5)[:,None,None],X[0]+(X[1]-X[0])*tA,X[1]+(X[2]-X[1])*tB)
            u=pos[:,1]-pos[:,0]; v=pos[:,2]-pos[:,0]; s.g[ti]=0.5*(u[:,0]*v[:,1]-u[:,1]*v[:,0])
        s.g*=np.sign(s.g[:,NG//2])[:,None]
        W=G['W']; s.W=W; Wr=W.max()
        nz=set(G['d']['nozzle']['vertices']); narrow=W<0.25*Wr
        seed=[t for t,tri in enumerate(T) if (set(tri)&nz) and narrow[t]]; cond=set(seed); stk=list(seed)
        while stk:
            t=stk.pop()
            for u in G['adj'][t]:
                if narrow[u] and u not in cond: cond.add(u); stk.append(u)
        s.conduit=np.array(sorted(cond),dtype=int); s.isc=np.isin(np.arange(nT),s.conduit)
        C=G['C']; Dc=np.linalg.norm(C[:,None,:]-C[None,:,:],axis=2)
        s.nu=np.array([W[Dc[t]<=rho*W[t]].max()/W[t]-1 for t in range(nT)])   # relative narrowness (bottleneck indicator)
        s.nu[s.isc]=0
        s.kap=np.minimum(kappa*s.nu,kcap)
        s.PIt=PI[None,:]*(1+s.kap[:,None]*SB[None,:]); s.pk0=PI[np.argmax(np.where(FG<FV,PI,-1))]
        low=FG<FV
        s.ipk=np.argmax(np.where(low[None,:],s.PIt,-1),axis=1)
        s.ivm=np.array([s.ipk[t]+np.argmin(s.PIt[t,s.ipk[t]:NG//2+1]) for t in range(nT)])
        for t in range(nT):
            s.PIt[t,:s.ipk[t]+1]=np.maximum.accumulate(s.PIt[t,:s.ipk[t]+1])
            s.PIt[t,s.ivm[t]:]=np.maximum.accumulate(s.PIt[t,s.ivm[t]:])
        ar=np.arange(nT); s.pk=s.PIt[ar,s.ipk]; s.vm=s.PIt[ar,s.ivm]
        s.beta,s.q,s.gamma,s.eps=beta,q,gamma,eps
        s.Astd=s.g[:,NG//2].sum(); s.Aref=math.sqrt(s.Astd)
        C=G['C']; s.elen=np.median([np.linalg.norm(C[a]-C[b]) for a in range(nT) for b in G['adj'][a]])
    def dist(s,p=None,nozzle=False):
        """resistance distance: Dijkstra on triangle adjacency, edge cost |dc|*(Wmax/W)^q; point source is continuous in p."""
        C=s.G['C']; w=s.eps+np.maximum(0,(s.W.max()/s.W)**s.q-1); D=np.full(s.nT,np.inf); h=[]
        if nozzle:
            for t in s.conduit: D[t]=0.0; h.append((0.0,int(t)))
        else:
            d=np.linalg.norm(C-np.array(p),axis=1)
            for t in np.where(d<=max(3*s.elen,d.min()))[0]: D[t]=d[t]*w[t]; h.append((D[t],int(t)))
        heapq.heapify(h)
        while h:
            dd,t=heapq.heappop(h)
            if dd>D[t]: continue
            for u in s.G['adj'][t]:
                nd=dd+np.linalg.norm(C[t]-C[u])*0.5*(w[t]+w[u])
                if nd<D[u]: D[u]=nd; heapq.heappush(h,(nd,u))
        return D/s.Aref
    def _inv(s,P,lo,hi):
        nT=s.nT; ar=np.arange(nT); a=lo.copy(); b=hi.copy()
        below=P<=s.PIt[ar,a]; above=P>=s.PIt[ar,b]
        for _ in range(12):
            m=(a+b)//2; go=s.PIt[ar,m]<=P; a=np.where(go,m,a); b=np.where(go,b,m)
        pa=s.PIt[ar,a]; pb=s.PIt[ar,b]; fr=np.clip(np.where(pb>pa,(P-pa)/np.maximum(pb-pa,1e-300),0),0,1)
        return np.where(below,lo,np.where(above,hi,a+fr))
    def area_at(s,x):
        i=np.clip(np.floor(x).astype(int),0,NG-2); fr=x-i; ar=np.arange(s.nT)
        return s.g[ar,i]*(1-fr)+s.g[ar,i+1]*fr
    def fill_state(s,st,P):
        x=st['x'].copy(); o=st['act']; fr=st['front']
        if o.any(): x[o]=s._inv(P,s.ivm,np.full(s.nT,NG-1))[o]
        if fr.any(): x[fr]=s._inv(P,np.zeros(s.nT,int),s.ipk)[fr]
        x[s.isc]=st['xc']; return x
    def total(s,st,P): return s.area_at(s.fill_state(st,P)).sum()
    def solveP(s,st,A):
        lo,hi=0.0,2.0
        while s.total(st,hi)<A and hi<1e6: lo=hi; hi*=2
        for _ in range(40):
            m=0.5*(lo+hi)
            if s.total(st,m)<A: lo=m
            else: hi=m
        return hi
    def sources(s,st,D):
        src=np.zeros(s.nT,bool)
        if st['nozzle']:
            for t in s.conduit:
                for u in s.G['adj'][t]: src[u]=True
        else: src[int(np.argmin(D))]=True
        src&=~s.isc
        for t in st.get('extra',()): src[t]=True
        return src
    def topo(s,st,D):
        """active component K = open zones connected through open zones to a source; frontier = sealed zones adjacent to K, plus sealed sources.
        open zones outside K are frozen (trapped) at their committed fill."""
        o=st['open']; src=s.sources(st,D); K=np.zeros(s.nT,bool); stk=[t for t in np.where(src&o)[0]]
        for t in stk: K[t]=True
        while stk:
            t=stk.pop()
            for u in s.G['adj'][t]:
                if o[u] and not K[u]: K[u]=True; stk.append(u)
        fr=src&~o
        for t in np.where(K)[0]:
            for u in s.G['adj'][t]: fr[u]=True
        st['act']=K; st['front']=fr&~o&~s.isc
    def materialize(s,st,P): st['x']=s.fill_state(st,P)
    def fglob(s,A):
        lo,hi=0.0,1.0
        for _ in range(40):
            m=0.5*(lo+hi)
            if s.A_of_fill(m)<A: lo=m
            else: hi=m
        return 0.5*(lo+hi)
    def sweep(s,st,A1,D,log=None):
        """quasi-static continuation of the local allocation from committed state st to total reference area A1.
        Active component shares one allocation pressure P; entry of frontier zone t when P >= E_t(A)=(EEND+(pk0-EEND)h)(1+h b_t),
        h=hrel(fglob(A)), b_t=kap_t+beta*D_t; collapse of active zone when P < C_t=vm_t(1+gamma(1-D_t)); a zone opening next to a
        frozen open component merges it (shared P from then on). Events in level order, ties by (b_t | -C_t, index)."""
        Dh=np.minimum(D,4.0); b=s.kap+s.beta*Dh; Cc=s.vm*(1+s.gamma*np.maximum(0,1-Dh))
        st=dict(st); st['open']=st['open'].copy(); st['x']=st['x'].copy(); st['extra']=set(st.get('extra',()))
        s.topo(st,D)
        Ac=st['A'] if 'A' in st else s.area_at(st['x']).sum()
        dirn=1 if A1>=Ac else -1; fresh=set(); n=0
        def E(t,A):
            h=hrel(s.fglob(A)); return (EEND+(s.pk0-EEND)*h)*(1+h*b[t])
        def flip(t,P,op):
            s.materialize(st,P); st['open'][t]=op
            if not op:   # collapse: redistribute over the still-connected set first, then let cut-off parts become trapped
                st['act'][t]=False; st['front'][t]=True; s.materialize(st,s.solveP(st,Ac))
            s.topo(st,D)
            st.setdefault('dbg',[]).append(('open' if op else 'close',t,round(Ac,8),round(P,5)))
            if log is not None: log.append(('open' if op else 'close',t,Ac,P))
        while True:
            n+=1
            if n>=3000: raise RuntimeError('event loop, last events %s'%(st.get('dbg',[])[-6:]))
            P=s.solveP(st,Ac); fr=st['front']; o=st['act']
            if P>1e5:   # active part cannot hold its share (cut off at the vent): the nearest trapped component rejoins
                cand=[int(t) for t in np.where(st['open']&~st['act'])[0]]
                if cand:
                    t=min(cand,key=lambda t:(D[t],t)); st['extra'].add(t); s.topo(st,D); continue
            c=np.where(fr)[0] if dirn>0 else np.zeros(0,int)   # no openings while the reference area decreases
            if c.size:
                t=int(c[np.lexsort((c,b[c]))][0])
                if P>=E(t,Ac): flip(t,P,True); fresh.add(t); continue
            c=[int(t) for t in np.where(o&(P<Cc))[0] if t not in fresh]
            if c: flip(sorted(c,key=lambda t:(-Cc[t],t))[0],P,False); continue
            if dirn>0:
                if not fr.any(): break
                c=np.where(fr)[0]; t=int(c[np.lexsort((c,b[c]))][0])
                if s.solveP(st,A1)<E(t,A1): break
                lo,hi=Ac,A1
                for _ in range(26):
                    m=0.5*(lo+hi)
                    if s.solveP(st,m)<E(t,m): lo=m
                    else: hi=m
                Ac=hi; fresh={t}; flip(t,s.solveP(st,Ac),True)
            else:
                c=[int(t) for t in np.where(o)[0]]
                if not c:
                    An=s.total(st,0.0)
                    if An<=A1: break
                    cand=[int(t) for t in np.where(st['open']&~st['act'])[0]]
                    if not cand: break
                    Ac=An; t=min(cand,key=lambda t:(D[t],t)); s.materialize(st,0.0); st['extra'].add(t); s.topo(st,D); continue
                t=sorted(c,key=lambda t:(-Cc[t],t))[0]; An=s.total(st,Cc[t])
                if An<=A1: break
                Ac=An; fresh=set(); flip(t,Cc[t],False)
        if s.total(st,0.0)>A1+1e-15:   # still infeasible: release everything trapped
            for t in np.where(st['open']&~st['act'])[0]: st['extra'].add(int(t))
            s.topo(st,D)
        P=s.solveP(st,A1); st['x']=s.fill_state(st,P); st['P']=P; st['A']=A1; st['events']=n
        return st
    def initial(s,f0=0.0,allopen=False,nozzle=True):
        return dict(open=np.full(s.nT,allopen)&~s.isc,x=np.full(s.nT,f0*(NG-1)),xc=f0*(NG-1),front=np.zeros(s.nT,bool),act=np.zeros(s.nT,bool),nozzle=nozzle)
    def fills(s,st): return st['x']/(NG-1)
    def A_of_fill(s,f): return s.area_at(np.full(s.nT,f*(NG-1))).sum()
