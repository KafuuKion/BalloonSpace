from chk3 import *
neg_mh=front.mh_for(sh,0)
def order(mhval,h=1/240,secs=8,A1=1.0,src=noz,shp=None):
    s=shp or sh
    mh_save=front.mh_for
    front.mh_for=lambda s_,hh: mhval/(120*hh)
    a=s.Adef.copy(); first={}
    sched=ramp(s,A1,secs,h=h)
    # manual loop to track order
    mh=mhval
    for it,(A,mode) in enumerate(sched):
        lg=ls*np.sqrt(A/s.A.sum()); Fg=0.5*(lg-1)/(ls-1) if lg<=ls else 0.5
        tt=np.clip((Fg-0.4)/0.1,0,1); PiE=0.06*(1-tt*tt*(3-2*tt))
        D=s.dist(src,a); prem=PiE*D/(D+s.Dhalf)+0.002
        a,L=step_box(s,a,A,prem,np.full(s.K,0.002),mh,s.Adef*0.999,s.Amax)
        f=fillnorm(s,a)
        for k in range(s.K):
            if k not in first and f[k]>0.2: first[k]=(round(it*h,2),round(A/s.A.sum(),3))
    front.mh_for=mh_save
    return [(s.names[k],first[k]) for k in sorted(first,key=lambda k:first[k])]
for sc in [1.0,0.5,0.25,2.0]:
    print("notes nozzle 10s->1.0, mh=%.2f x FOLF:"%sc,order(neg_mh*sc,secs=10))
for secs in [2,1]:
    print("notes nozzle %ds->1.0, FOLF mh:"%secs,order(neg_mh,secs=secs))
