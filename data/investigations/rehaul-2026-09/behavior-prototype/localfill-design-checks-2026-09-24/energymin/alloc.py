import math,sys
sys.path.insert(0,__import__('os').path.dirname(__file__))
from fast import P,finv
FPK,FV=0.035,0.230
FOPEN=0.230
HYST=False
PPK,PVAL,F0,F3=4.488,3.834,0.0118,0.525
def sstep(x): x=min(max(x,0),1); return x*x*(3-2*x)
class Shape:
    def __init__(s,names,cap,edges):
        s.names=names; s.cap=cap; s.edges=edges  # edges: (a,b,r_kPa)
def fills(sh,v): return [finv(v[k]/sh.cap[k]) for k in range(len(v))]
GEO=None
KG=0.0
def pres(sh,v,k):
    p=P(finv(v[k]/sh.cap[k]))
    if GEO is not None: p+=KG*(v[k]-GEO[k])/sh.cap[k]
    return p
def pv(sh,v,k,d):
    w=list(v); w[k]+=d; p=pres(sh,w,k)
    if HYST:
        f=finv(w[k]/sh.cap[k])
        if d>0 and FPK<=f<=F3: p=max(p,PPK)
        if d<0 and F0<=f<=FV: p=min(p,PVAL)
    return p
def relax(sh,v,r_eff,tol=1e-3,maxsweep=400):
    # Gauss-Seidel over edges in index order; move volume from high to low pressure until |dP|<=r
    for sweep in range(maxsweep):
        moved=False
        for ei,(a,b,_) in enumerate(sh.edges):
            r=r_eff[ei]; pa,pb=pres(sh,v,a),pres(sh,v,b)
            if HYST:
                # transfer a->b needs Pdown_a - Pup_b > r (small probe of direction)
                e=1e-9
                if pv(sh,v,a,-e)-pv(sh,v,b,e)>r+tol: hi,lo=a,b
                elif pv(sh,v,b,-e)-pv(sh,v,a,e)>r+tol: hi,lo=b,a
                else: continue
            else:
                if abs(pa-pb)<=r+tol: continue
                hi,lo=(a,b) if pa>pb else (b,a)
            # first root of g(d)=P_hi(v_hi-d)-P_lo(v_lo+d)-r on d in (0,v_hi]: march then bisect (first local min along the line)
            g=lambda d:(pv(sh,v,hi,-d)-pv(sh,v,lo,d)-r)
            dmax=v[hi]*0.999; n=64; d0=0.0; found=None
            for i in range(1,n+1):
                d1=dmax*i/n
                if g(d1)<=0: found=(d0,d1); break
                d0=d1
            if not found: d=dmax
            else:
                lo_,hi_=found
                for _ in range(40):
                    m=(lo_+hi_)/2
                    if g(m)>0: lo_=m
                    else: hi_=m
                d=(lo_+hi_)/2
            v[hi]-=d; v[lo]+=d; moved=True
        if not moved: return sweep
    return -1
def run(sh,src_w,total,steps,report,label,kg=0.0,tau_steps=12):
    global GEO,KG
    n=len(sh.cap); v=[1e-6*c for c in sh.cap]
    GEO=list(v) if kg>0 else None; KG=kg; maxjump=0.0
    dV=total/steps; out=[]
    print("==",label); print("  Vin  "+" ".join("%6s"%x for x in sh.names))
    for it in range(1,steps+1):
        f=fills(sh,v)
        import os
        agg=max if os.environ.get('OPENMAX') else min
        r_eff=[r*(1-sstep((agg(f[a],f[b])-FPK)/(FOPEN-FPK))) for (a,b,r) in sh.edges]  # frozen at segment start
        for k,w in src_w.items(): v[k]+=dV*w
        fb=fills(sh,v); relax(sh,v,r_eff); fa=fills(sh,v)
        maxjump=max(maxjump,max(abs(x-y) for x,y in zip(fa,fb)))
        if GEO is not None: GEO=[g+(x-g)/tau_steps for g,x in zip(GEO,v)]
        if it%report==0:
            f=fills(sh,v); out.append(f)
            print(" %5.2f "%(it*dV)+" ".join("%6.3f"%x for x in f))
    print('  max per-segment |df| of any node (excluding the injected share): %.3f'%maxjump)
    return v
