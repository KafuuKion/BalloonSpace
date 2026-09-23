import numpy as np, json, sys, time
from srcflow import *
from check import *
SH=sys.argv[1:] or ["treble","notes","bunny"]
res={}
for sh in SH:
    t0=time.time(); I=load(sh); T=I['tris']; nb=I['nb']; loops=I['loops']
    N=I['mat']['standard']; An=areas(N[:nb],loops)
    smax0=np.log(RHO_A); kappa=-np.log(RHO_H)/smax0
    F=MaxFlow(I,kappa)
    if not F.ok_knot: print(sh,"KNOT BLOCK ORDER FAIL"); 
    ss,Xs=F.run(smax0)
    Am=areas(Xs[-1][:nb],loops); smax=smax0+np.log(RHO_A*An[2]/Am[2])   # one deterministic recalibration pass
    ss,Xs=F.run(smax)
    Dm=DeflMap(I); taus=np.linspace(0,1,17); Ds=[Dm.apply(N,t) for t in taus]
    path=Ds+Xs[1:]  # fill 0..1 : 17 deflate samples (tau), 16 max samples
    fills=list(taus*0.5)+list(0.5+0.5*ss[1:]/smax)
    r=dict(smax=smax,kappa=kappa,uJ_mm=Dm.uJ*1e3,a1_mm=Dm.a1*1e3,Lb_mm=Dm.Lb*1e3,knot_u_k_mm=F.u_k*1e3,knot_u_r_mm=F.u_r*1e3,
           samples=len(path))
    A0=tri_areas(N,T)
    # per sample checks
    minTri=[];cross=[];gaps=[];nets=[];holes=[]
    for X in path:
        a=tri_areas(X,T); minTri.append(a.min()); c,g=boundary_check(X[:nb],loops); cross.append(c); gaps.append(g)
        o,h,nt=areas(X[:nb],loops); nets.append(nt/An[2]); holes.append(h/An[1] if An[1]>0 else np.nan)
    segmins=[seg_min(path[i],path[i+1],T).min() for i in range(len(path)-1)]
    D=path[0]; M=path[-1]
    r['net_ratio_d']=nets[0]; r['net_ratio_m']=nets[-1]; r['hole_ratio_d']=holes[0]; r['hole_ratio_m']=holes[-1]
    r['net_monotone']=bool(np.all(np.diff(nets)>0))
    r['hole_ratio_along_max']= [round(x,4) for x in holes[16:]] if An[1]>0 else None
    r['minTri_mm2_sample_min']=float(min(minTri)*1e6); r['pathSegMinTri_mm2']=float(min(segmins)*1e6)
    r['minTri_mm2_D_N_M']=[float(minTri[0]*1e6),float(minTri[16]*1e6),float(minTri[-1]*1e6)]
    r['boundaryCrossings_max_over_path']=int(max(cross)); r['gap5_mm_D_N_M']=[gaps[0]*1e3,gaps[16]*1e3,gaps[-1]*1e3]; r['gap5_min_path_mm']=min(gaps)*1e3
    # direct 2-segment linear interpolation compatibility (current Kernel positions(at:))
    r['linearInterp_minTri_mm2_DN_NM']=[float(seg_min(D,N,T).min()*1e6),float(seg_min(N,M,T).min()*1e6)]
    rd=tri_areas(D,T)/A0; rm=tri_areas(M,T)/A0
    r['triRatio_d_min_med_max']=[float(rd.min()),float(np.median(rd)),float(rd.max())]
    r['triRatio_m_min_med_max']=[float(rm.min()),float(np.median(rm)),float(rm.max())]
    # shape recognisability: similarity fit to normal of outer ring excluding nozzle+neck vertices
    n=loops[0]['count']; excl=set(Dm.neckv)
    body=[i for i in range(n) if i not in excl]
    sD=simfit(N[body],D[body]); sM=simfit(N[body],M[body])
    r['simfit_body_outer_D']=[sD[0],sD[1]*1e3,sD[2]*1e3]; r['simfit_body_outer_M']=[sM[0],sM[1]*1e3,sM[2]*1e3]
    for L in loops[1:]:
        ids=list(range(L['start'],L['start']+L['count'])); sh_=simfit(N[ids],M[ids]); r['simfit_hole_M']=[sh_[0],sh_[1]*1e3]
        # hole minimal width proxy: PCA minor axis std ratio
        def minor(Q): c=Q-Q.mean(0); return np.sqrt(np.linalg.eigvalsh(np.cov(c.T)))
        r['hole_pca_std_mm_N_M']=[list(minor(N[ids])*1e3),list(minor(M[ids])*1e3)]
    # nozzle semantics
    nzN=nozzle(N,I); nzD=nozzle(D,I); nzM=nozzle(M,I); lam=np.sqrt(nets[-1])
    r['nozzle_mm_N']={k:v*1e3 for k,v in nzN.items()}
    r['nozzle_ratio_D']={k:nzD[k]/nzN[k] for k in nzN}
    r['nozzle_ratio_Mraw']={k:nzM[k]/nzN[k] for k in nzN}
    r['nozzle_ratio_M269norm']={k:nzM[k]/nzN[k]/lam for k in nzN}
    # knot block rigidity: pairwise distances among knot+lip vertices normal vs max
    kl=list(I['knot'])+list(I['lip']); dN=np.array([np.linalg.norm(N[i]-N[j]) for i in kl for j in kl]); dM=np.array([np.linalg.norm(M[i]-M[j]) for i in kl for j in kl])
    r['knotBlock_maxDistChange_um']=float(np.max(np.abs(dN-dM))*1e6)
    # upper neck (junction->root) length: axial extent of neck chain vertices
    ax=I['axis']
    def neckspan(X): v=X[Dm.neckv]; u=(v-X[list(I['lip'])].mean(0))@ax; return -u.min()
    r['upperNeck_axial_mm_N_D_M']=[neckspan(N)*1e3,neckspan(D)*1e3,neckspan(M)*1e3]
    r['time_s']=time.time()-t0
    res[sh]=r
    np.savez(f'path_{sh}.npz',fills=np.array(fills),path=np.array(path),T=T,nb=nb)
    print(sh,json.dumps(r,default=float),flush=True)
json.dump(res,open('assets_'+'_'.join(SH)+'.json','w'),indent=1,default=float)
