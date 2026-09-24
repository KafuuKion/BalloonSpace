from chk7 import mh_vec, mk, fillnorm, np, ls
import front as F
s,noz=mk('notes')
for label,mh in [("scalar mu (doc/FOLF)",F.__dict__['mh_for'].__wrapped__(s,1/240) if hasattr(F.mh_for,'__wrapped__') else None)]:
    pass
import importlib; importlib.reload(F)
mhs=F.mh_for(s,1/240); mhv=mh_vec(s,1/240)
for f0 in [0.6,0.2]:
    l0=1+2*f0*(ls-1) if f0<=0.5 else None
    lam=l0 if l0 else ls
    a0=s.A*(lam/ls)**2
    for lab,mh in [("scalar",mhs),("per-region",mhv)]:
        a=a0.copy(); zero=np.zeros(s.K)
        for it in range(240):
            a,L=F.step(s,a,a.sum()+0.002*s.A.sum()/240*10,zero,zero,mh)
        f=fillnorm(s,a); print("f0=%.1f %-10s after 1s uniform-source steps: spread max-min=%.3e"%(f0,lab,f.max()-f.min()), np.round(f,4))
