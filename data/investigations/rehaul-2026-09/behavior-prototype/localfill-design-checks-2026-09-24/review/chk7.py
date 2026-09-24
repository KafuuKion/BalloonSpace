from chk6 import *
def mh_vec(s,h):
    aa=np.linspace(s.Adef*1.0001,s.Amax*0.999,4000)
    dP=np.diff(s.P(aa),axis=0)/np.diff(aa,axis=0)
    return 0.9/np.maximum(1e-9,-dP.min(axis=0))
save=front.mh_for
front.mh_for=mh_vec
import front as F
for which,src in [('notes',None),('bunny',(2,(-3,22)))]:
    for secs in [10,3,0.75]:
        s,noz=mk(which); src2=src or noz
        first={}; tr=[]
        def hk(it,a,s=s):
            f=fillnorm(s,a); tr.append(f)
            for k in range(s.K):
                if k not in first and f[k]>0.2: first[k]=round(it/240,2)
        F.run(s,src2,ramp(s,1.0,secs),0.06,log_every=10**9,hook=hk)
        tr=np.array(tr); k0=min(first,key=first.get); i=np.argmax(tr[:,k0]>=0.45)
        print(which,secs,"per-region mu:",[s.names[k] for k in sorted(first,key=first.get)],"others when first>=0.45:",round(float(np.delete(tr[i],k0).max()),3), "end",tr[-1])
