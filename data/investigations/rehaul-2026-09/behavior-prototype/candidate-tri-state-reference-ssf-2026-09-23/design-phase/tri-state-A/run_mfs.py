import numpy as np, json, sys
from srcflow import *; from check import *; from mfs import *
for sh in sys.argv[1:]:
    I=load(sh); T=I['tris']; nb=I['nb']; loops=I['loops']; N=I['mat']['standard']; An=areas(N[:nb],loops)
    smax=np.log(RHO_A); kappa=-np.log(RHO_H)/smax
    F=MaxFlowMFS(I,kappa); ss,Xs=F.run(smax)
    Am=areas(Xs[-1][:nb],loops); smax=smax+np.log(RHO_A*An[2]/Am[2]); F=MaxFlowMFS(I,kappa); ss,Xs=F.run(smax)
    M=Xs[-1]; r={}
    r['net_m']=areas(M[:nb],loops)[2]/An[2]; r['hole_m']=areas(M[:nb],loops)[1]/An[1]
    r['minTri_samples_mm2']=min(tri_areas(X,T).min() for X in Xs)*1e6
    r['pathSeg_mm2']=min(seg_min(Xs[i],Xs[i+1],T).min() for i in range(len(Xs)-1))*1e6
    r['cross']=max(boundary_check(X[:nb],loops)[0] for X in Xs); r['gap5_m_mm']=boundary_check(M[:nb],loops)[1]*1e3
    for L in loops[1:]:
        ids=list(range(L['start'],L['start']+L['count'])); f=simfit(N[ids],M[ids]); r['hole_simfit']=[f[0],f[1]*1e3,f[2]*1e3]
        c=lambda Q: list(np.sqrt(np.linalg.eigvalsh(np.cov((Q-Q.mean(0)).T)))*1e3); r['hole_pca']=[c(N[ids]),c(M[ids])]
    n=loops[0]['count']; body=list(range(6,n-6)); f=simfit(N[body],M[body]); r['outer_simfit']=[f[0],f[1]*1e3,f[2]*1e3]
    r['mfs_resid_max']=max(F.resids); r['fail']=list(set(F.mfs.fail))
    rm=tri_areas(M,T)/tri_areas(N,T); r['triRatio']=[rm.min(),np.median(rm),rm.max()]
    print(sh,json.dumps(r,default=float))
    np.savez(f'pathmax_mfs_{sh}.npz',ss=ss,path=np.array(Xs))
