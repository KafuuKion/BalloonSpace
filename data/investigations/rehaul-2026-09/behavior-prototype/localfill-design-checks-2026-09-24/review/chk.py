from shapes import *
import numpy as np
np.set_printoptions(precision=4, suppress=True)
# E: fill conventions of tub features
LPK,LV,LC=1.476,3.029,4.421
lin=lambda l:0.5*(l-1)/(ls-1)
area=lambda l:0.5*(l*l-1)/(ls*ls-1)
print("lambda-linear fills peak/valley/Cback:",lin(LPK),lin(LV),lin(LC)," area fills:",area(LPK),area(LV),area(LC))
# A: Lambda trace notes nozzle
sh=notes(); noz=(0,(-2,-4)); sh.fade=True; sh.Dhalf=float(np.median(sh.dist(noz,sh.Adef)))
Ls=[];tr=[]
import front
orig=front.step
def st(*a,**k):
    r=orig(*a,**k); Ls.append(r[1]); return r
front.step=st
rows,a=front.run(sh,noz,ramp(sh,1.10,10),0.06,hook=lambda it,a: tr.append(fillnorm(sh,a)))
front.step=orig
Ls=np.array(Ls); tr=np.array(tr)
for k,n in enumerate(sh.names):
    i=np.argmax(tr[:,k]>0.2); print(n,"crosses 0.2 at t=%.3f Lambda max in prior 0.2s=%.4f, fills of others max(excl opened)="%(i/240,Ls[max(0,i-48):i+1].max()))
# B: convexity with h_ref-based mu at larger h
mh_ref=front.mh_for(sh,1/120)
aa=np.linspace(sh.Adef*1.0001,sh.Amax*0.999,4000); dP=(np.diff(sh.P(aa),axis=0)/np.diff(aa,axis=0))
for h in [1/240,1/120,1/60,1/30]:
    mh=mh_ref*120*h
    print("h=1/%d min slope P'+1/(mu h) = %.4g"%(round(1/h),(dP+1/mh).min()))
# per region: f-rate at which each region can move per step at unit pressure excess
print("mu h (area per pressure) =",mh_ref*2/2, " df per step per 0.1 Pstd excess by region:",0.1*mh_ref/2/(sh.A))
