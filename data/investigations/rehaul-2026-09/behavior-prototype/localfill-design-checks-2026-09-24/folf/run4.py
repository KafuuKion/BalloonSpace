# (a) cursor symmetry sensitivity on bunny head; (b) split consistency h vs h/2 with same mobility mu;
# (c) snap duration; (d) deflation from nozzle after notesR history.
import sys
from shapes import *
test=sys.argv[1]
if test=='sym':
    sh=bunny(); noz=(0,(0,-8)); sh.Dhalf=float(np.median(sh.dist(noz,sh.Adef)))
    qL,qR=np.array([-2,16.]),np.array([2,16.])
    for x in [0.0,1e-6,1e-3,0.05,0.5]:
        s=np.array([x,11.])
        base=sh.dist((1,(0,11)),sh.Adef)
        orig=sh.dist
        def d2(src,a,orig=orig,s=s):
            D=orig((1,tuple(s)),a); l=sh.lam(a); r1=(sh.wref/(sh.w[1]*l[1]/ls))**sh.gamma
            D=D.copy(); D[2]+=r1*(np.linalg.norm(s-qL)-np.linalg.norm(sh.c[1]-qL)); D[3]+=r1*(np.linalg.norm(s-qR)-np.linalg.norm(sh.c[1]-qR)); return D
        sh.dist=d2
        rows,a=run(sh,None,ramp(sh,0.60,5),0.06,log_every=100000)
        sh.dist=orig
        f=fillnorm(sh,a); print(f"x={x:g}: fills at A=0.60 Astd:",np.round(f,4))
elif test=='split':
    sh=notes(); noz=(0,(-2,-4)); sh.Dhalf=float(np.median(sh.dist(noz,sh.Adef)))
    out={}
    for h in [1/120,1/240,1/480]:
        import front
        mh_ref=front.mh_for(sh,1/120)  # mu fixed from h_ref=1/120
        mu=mh_ref*120
        front_mh=front.mh_for
        front.mh_for=lambda sh_,hh,mu=mu: mu*hh
        rows,a=front.run(sh,noz,ramp(sh,0.5,4,h=h),0.06,h=h,log_every=10**9)
        front.mh_for=front_mh
        out[h]=fillnorm(sh,a); print(f"h=1/{round(1/h)} fills:",np.round(out[h],4))
    e1=np.abs(out[1/120]-out[1/480]).max(); e2=np.abs(out[1/240]-out[1/480]).max(); print("err vs 1/480:",e1,e2,"ratio",e1/e2)
elif test=='snap':
    sh=notes(); noz=(0,(-2,-4)); sh.Dhalf=float(np.median(sh.dist(noz,sh.Adef)))
    tr=[]
    rows,a=run(sh,noz,ramp(sh,0.5,4),0.06,log_every=10**9,hook=lambda it,a: tr.append(fillnorm(sh,a)))
    tr=np.array(tr); h=1/240
    for k in [0,1,2,3]:
        f=tr[:,k]; i0=np.argmax(f>0.08); i1=np.argmax(f>0.40)
        print(sh.names[k],"fill 0.08->0.40 in",round((i1-i0)*h,3),"s at t=",round(i0*h,2))
    # max per-step change of any region
    print("max |df| per step",np.abs(np.diff(tr,axis=0)).max())
elif test=='deflate':
    sh=notes(); noz=(0,(-2,-4)); sh.Dhalf=float(np.median(sh.dist(noz,sh.Adef)))
    a0=np.load('a_notesR.npy')  # history: cursor-inflated at right head to 1.10
    A0=a0.sum()
    sched=[(A0+(0.05*sh.A.sum()*1.0-A0)*(i+1)/2400,'out') for i in range(2400)]
    rows,a=run(sh,None,sched,0.06,vent_src=noz,a_init=a0,log_every=120)
    show("notes deflate via nozzle (left head) from notesR end state",sh,rows)
