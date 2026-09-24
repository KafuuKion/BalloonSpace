from shapes import *
import numpy as np, front, sys
np.set_printoptions(precision=3, suppress=True)
def mk(which):
    if which=='notes': s=notes(); noz=(0,(-2,-4))
    else: s=bunny(); noz=(0,(0,-8))
    s.fade=True; s.Dhalf=float(np.median(s.dist(noz,s.Adef))); return s,noz
neg={}
def order(which,scale,secs,h=1/240,src=None,A1=1.0,fix=True):
    s,noz=mk(which); src=src or noz
    base=front.mh_for(s,h)
    save=front.mh_for; front.mh_for=lambda s_,hh: base*scale
    first={}; tr=[]
    def hk(it,a):
        f=fillnorm(s,a); tr.append(f)
        for k in range(s.K):
            if k not in first and f[k]>0.2: first[k]=round(it*h,2)
    front.run(s,src,ramp(s,A1,secs,h=h),0.06,h=h,log_every=10**9,hook=hk)
    front.mh_for=save
    tr=np.array(tr)
    # locality: max other fill when first region reaches 0.45
    k0=min(first,key=first.get); i=np.argmax(tr[:,k0]>=0.45)
    oth=np.delete(tr[i],k0).max() if tr[i,k0]>=0.45 else None
    return [s.names[k] for k in sorted(first,key=first.get)], oth
mode=sys.argv[1] if len(sys.argv)>1 and __name__=="__main__" else ""
if mode=='mu':
    for sc in [1.0,0.5,0.25,2.0]:
        print("notes 10s mh x%.2f"%sc,order('notes',sc,10))
elif mode=='rate':
    for secs in [3,1.5,0.75]:
        print("notes nozzle %gs"%secs,order('notes',1.0,secs))
        print("bunny ear %gs"%secs,order('bunny',1.0,secs,src=(2,(-3,22))))
