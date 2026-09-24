from chk7 import mh_vec, mk, ramp, fillnorm, np
import front as F
for sc in [0.5,0.25]:
    F.mh_for=lambda s,h,sc=sc: mh_vec(s,h)*sc
    s,noz=mk('notes'); first={}
    def hk(it,a):
        f=fillnorm(s,a)
        for k in range(s.K):
            if k not in first and f[k]>0.2: first[k]=it
    F.run(s,noz,ramp(s,1.0,3),0.06,log_every=10**9,hook=hk)
    print("per-region mu x",sc,[s.names[k] for k in sorted(first,key=first.get)])
