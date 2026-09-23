import numpy as np, json
from srcflow import *; from check import *
out={}
# 1 determinism: two runs bitwise
I=load('treble'); k=-np.log(RHO_H)/np.log(RHO_A)
a=MaxFlow(I,k).run(0.5453579043940429)[1][-1]; b=MaxFlow(I,k).run(0.5453579043940429)[1][-1]
out['determinism_maxabs_m']=float(np.max(np.abs(a-b)))
# 2 slab contamination for deflated map
for sh in ["round","treble","notes","bunny","donut","heart","rabbit-cookie"]:
    I=load(sh); Dm=DeflMap(I); X=I['mat']['standard']; R=X-Dm.O; u=R@Dm.ax; w=np.abs(R@Dm.pp)
    neck=set(Dm.neckv)
    hard=int(np.sum((u>Dm.uJ)&(w>Dm.a2)))
    band=int(np.sum((u>Dm.uJ-Dm.Lb)&(u<=Dm.uJ)&(w>Dm.a2)))
    F=MaxFlow(I,k); kc=X[F.k_index_set].mean(0); rr=X-kc; uu=rr@F.ax; ww=np.abs(rr@F.pp)
    knotslab=int(np.sum((uu>F.u_r)&(ww<3*F.hwk)))
    out[sh]=dict(neckSlabBodyPts=hard,bandLateralPts=band,knotSlabPts=knotslab,nozzleOrderOK=bool(F.ok_knot),totalPts=len(X))
# 3 treble stress to s=3
I=load('treble'); T=I['tris']; nb=I['nb']; N=I['mat']['standard']; An=areas(N[:nb],I['loops'])
F=MaxFlow(I,k); ss,Xs=F.run(3.0,nsteps=960,nsave=32)
st=[]
for s_,X in zip(ss,Xs):
    ar=tri_areas(X,T); c,g=boundary_check(X[:nb],I['loops']); o,h,nt=areas(X[:nb],I['loops'])
    st.append((round(float(s_),3),float(h/An[1]),float(ar.min()*1e6),int((ar<=0).sum()),c,float(g*1e3)))
out['treble_stress']=st[::4]+[st[-1]]
json.dump(out,open('stress.json','w'),indent=1)
print(json.dumps(out,indent=0))
