from chk7 import mh_vec, mk, fillnorm, np, ls, ramp
import importlib, front as F
importlib.reload(F)
for which in ['notes','bunny']:
    s,noz=mk(which)
    for lab,mh in [("scalar",F.mh_for(s,1/240)),("per-region",mh_vec(s,1/240))]:
        a=s.Adef.copy(); t=np.full(s.K,0.002); out=[]
        for it,(A,m) in enumerate(ramp(s,1.0,5)):
            a,L=F.step(s,a,A,t,t,mh)
            if it%120==119: out.append(np.round(fillnorm(s,a),3))
        print(which,lab,"uniform placement, fills each 0.5s:"); [print("   ",o) for o in out]
