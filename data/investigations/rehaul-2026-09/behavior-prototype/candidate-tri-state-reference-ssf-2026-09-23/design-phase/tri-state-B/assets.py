import numpy as np, json, sys, time
from common import *
from solver import Author, loop_area_grad
RHO_H=0.8; HOLEMODE='shape'; WSHAPE=1e2; ITERS=3000; NECKW=0.0215*1000; LAM_FALLBACK=4.354
def smooth(x): x=np.clip(x,0,1); return x*x*(3-2*x)
def turning(P,L):
    q=P[L['start']:L['start']+L['count']]; e=np.roll(q,-1,0)-q; ep=np.roll(e,1,0)
    return np.arctan2(cross2(ep,e),np.sum(ep*e,1))
def simfit(A,B):
    ca,cb=A.mean(0),B.mean(0); a=A-ca; b=B-cb
    H=a.T@b; U,S,Vt=np.linalg.svd(H); D=np.diag([1,np.sign(np.linalg.det(Vt.T@U.T))]); R=Vt.T@D@U.T
    s=np.trace(np.diag(S)@D)/np.sum(a*a); r=b-(s*(R@a.T)).T
    return s,np.sqrt(np.mean(np.sum(r*r,1)))
def jratio(Xa,Xb,tris):
    return tri_area(Xb,tris)/tri_area(Xa,tris)
def chordJ(Xa,Xb,tris,An):  # min over segment of area / normal area
    return chord_min(Xa,Xb,tris)/An
def run(sh,steps=20,rho=RHO_H,verbose=True):
    t0=time.time()
    M=load(sh); n=M['n']; W=M['W']; tris=M['tris']; loops=M['loops']
    d=M['d']; lam=d['chambers'][0]['lambdaStd']
    S=np.vstack([np.eye(n),W])
    B={k:v*1000 for k,v in M['kf'].items()}   # mm
    XN=S@B['standard']; AN_t=tri_area(XN,tris)
    lipm=(B['standard'][M['lip'][0]]+B['standard'][M['lip'][1]])/2; ax=-M['axis']; lat=np.array([-ax[1],ax[0]])
    # neck end by profile rule on normal outer loop
    E0=edges_of([loops[0]]); P=B['standard']; u=(P-lipm)@ax; v=(P-lipm)@lat
    def width_at(Pb,uu,lipm,ax,lat):
        u=(Pb-lipm)@ax; v=(Pb-lipm)@lat; xs=[]
        for a,b in E0:
            if (u[a]-uu)*(u[b]-uu)<0: t=(uu-u[a])/(u[b]-u[a]); xs.append(v[a]+t*(v[b]-v[a]))
        xs=sorted(xs)
        for i in range(len(xs)-1):
            if xs[i]<=0<=xs[i+1]: return xs[i+1]-xs[i]
        return np.nan
    un=None
    for uu in np.arange(1.0,120,0.5):
        w=width_at(P,uu,lipm,ax,lat)
        if w>1.4*NECKW: un=uu;break
    dc=max(np.linalg.norm(P[i]-lipm) for i in M['nozv'])
    cent=(XN[tris[:,0]]+XN[tris[:,1]]+XN[tris[:,2]])/3; dt=np.linalg.norm(cent-lipm,axis=1)
    pinned=list(M['nozv'])
    au=Author(XN,tris,S,n,pinned,None)
    Lidx=[np.arange(L['start'],L['start']+L['count']) for L in loops]
    sg=[np.sign(loop_area(P,L)) for L in loops]
    
    netsign=[1]+[-1]*(len(loops)-1)
    def net(Pb): return sum(ns*abs(loop_area(Pb,L)) for ns,L in zip(netsign,loops))
    AhN=sum(abs(loop_area(P,L)) for L in loops[1:]); AN=net(P)
    rnet=net(B['max'])/net(P)
    # ---------- deflated
    ellD=np.log(1/lam)*smooth((dt-un)/NECKW)
    b=P.copy(); logD=[]
    for j in range(1,steps+1):
        t=j/steps; bp=b; b,E,it=au.solve(b,t*ellD,[],iters=ITERS)
        logD.append((t,it,au.last_grad,float(chordJ(S@bp,S@b,tris,AN_t).min())))
    BD=b
    # ---------- max
    k=np.sqrt(rnet); ellM=np.log(k)*smooth((dt-dc)/(0.5*NECKW))
    b=P.copy(); logM=[]
    for j in range(1,steps+1):
        t=j/steps
        terms=[(Lidx,[s_*ns for s_,ns in zip(sg,netsign)],AN*(1+t*(rnet-1)),1e3)]
        if HOLEMODE=='area' and len(loops)>1: terms.append((Lidx[1:],[-s_ for s_ in sg[1:]],AhN*(1+t*(rho-1)),1e3))
        au.shape_terms=[(Lidx[h],P[Lidx[h]],np.sqrt(1+t*(rho-1)),WSHAPE) for h in range(1,len(loops))] if HOLEMODE=='shape' else []
        bp=b; b,E,it=au.solve(b,t*ellM,terms,iters=ITERS)
        logM.append((t,it,au.last_grad,float(chordJ(S@bp,S@b,tris,AN_t).min())))
    BM=b; au.shape_terms=[]
    el=time.time()-t0
    out={'shape':sh,'lambdaStd':lam,'neck_end_u_mm':un,'cap_radius_mm':dc,'rnet_target':rnet,'solve_seconds':el}
    for tag,(bd,bm) in {'new':(BD,BM),'legacy':(B['deflated'],B['max'])}.items():
        XD=S@bd; XM=S@bm; r={}
        r['net_d/n']=net(bd)/AN; r['net_m/n']=net(bm)/AN
        if AhN>0: r['hole_d/n']=sum(abs(loop_area(bd,L)) for L in loops[1:])/AhN; r['hole_m/n']=sum(abs(loop_area(bm,L)) for L in loops[1:])/AhN
        jD=jratio(XN,XD,tris); jM=jratio(XN,XM,tris)
        r['J_defl_min']=float(jD.min()); r['J_defl_med']=float(np.median(jD)); r['J_max_min']=float(jM.min()); r['J_max_max']=float(jM.max())
        r['chordJmin_D->N']=float(chordJ(XD,XN,tris,AN_t).min()); r['chordJmin_N->M']=float(chordJ(XN,XM,tris,AN_t).min())
        # anisotropy of max and deflated relative to target
        i0,i1,i2=tris.T
        Dm=np.stack([XN[i1]-XN[i0],XN[i2]-XN[i0]],-1)
        for nm,X in (('defl',XD),('max',XM)):
            Ds=np.stack([X[i1]-X[i0],X[i2]-X[i0]],-1); sv=np.linalg.svd(Ds@np.linalg.inv(Dm),compute_uv=False)
            r['aniso_'+nm+'_max']=float((sv[:,0]/sv[:,1]).max()); r['aniso_'+nm+'_p95']=float(np.percentile(sv[:,0]/sv[:,1],95))
        # replay 65 fills (Kernel positions(at:) semantics)
        worst_gap=np.inf; crosses=0; minJ=np.inf; netcurve=[]
        for f in np.linspace(0,1,65):
            Bf=bd+(P-bd)*(f/0.5) if f<=0.5 else P+(bm-P)*((f-0.5)/0.5)
            Xf=S@Bf; minJ=min(minJ,(tri_area(Xf,tris)/AN_t).min())
            g,c=seg_dist_all(Bf,edges_of(loops)); worst_gap=min(worst_gap,g); crosses+=c; netcurve.append(net(Bf))
        r['replay65_minJ']=float(minJ); r['replay65_crossings']=crosses; r['replay65_min_nonadj_gap_mm']=float(worst_gap)
        r['replay65_net_monotone']=bool(np.all(np.diff(netcurve)>0))
        for nm,bb in (('defl',bd),('max',bm)):
            g,c=seg_dist_all(bb,edges_of(loops)); r['gap_'+nm+'_mm']=float(g); r['cross_'+nm]=c
        # deflated detail: body similarity fit (outer vertices beyond neck band)
        body=[i for i in range(loops[0]['count']) if np.linalg.norm(P[i]-lipm)>un+NECKW]
        s_,rms=simfit(P[body],bd[body]); r['defl_body_sim_scale']=s_; r['defl_body_sim_rms_mm']=rms; r['defl_body_sim_rms_rel']=rms/(s_*np.sqrt(AN))
        s_,rms=simfit(P[body],bm[body]); r['max_body_sim_scale']=s_; r['max_body_sim_rms_mm']=rms
        tn=turning(P,loops[0]); td=turning(bd,loops[0])
        r['defl_total_abs_turning_ratio']=float(np.abs(td).sum()/np.abs(tn).sum())
        r['defl_turn_sign_flips_vs_normal']=int(np.sum((np.sign(td)!=np.sign(tn))&(np.abs(tn)>0.02)))
        # nozzle identities
        for nm,bb in (('D',bd),('N',P),('M',bm)):
            R0,R1=M['root'];K0,K1=M['knot'];L0,L1=M['lip']
            rw=np.linalg.norm(bb[R0]-bb[R1]); kw=np.linalg.norm(bb[K0]-bb[K1]); lw=np.linalg.norm(bb[L0]-bb[L1])
            axl=np.linalg.norm((bb[L0]+bb[L1])/2-(bb[R0]+bb[R1])/2)
            r['nozzle_'+nm]=[round(rw,3),round(kw,3),round(lw,3),round(axl,3)]
        # upper neck (lip mid -> neck base vertices), raw and 269-normalized
        cands=[i for i in range(loops[0]['count']) if i not in M['nozv']]
        uu=(P-lipm)@ax; vv=(P-lipm)@lat
        left=min([i for i in cands if 0<vv[i]<0.75*NECKW and uu[i]<=un],key=lambda i:abs(uu[i]-(un-2)))
        right=min([i for i in cands if -0.75*NECKW<vv[i]<0 and uu[i]<=un],key=lambda i:abs(uu[i]-(un-2)))
        def neckmeas(bb):
            base=(bb[left]+bb[right])/2; lm=(bb[M['lip'][0]]+bb[M['lip'][1]])/2
            return np.linalg.norm(base-lm), np.linalg.norm(bb[left]-bb[right])
        ln,wn=neckmeas(P); lm_,wm_=neckmeas(bm)
        c=bm[:n].mean(0); sc=np.sqrt(AN/net(bm)); bmn=c+sc*(bm-c); lz,wz=neckmeas(bmn)
        r['upperneck_len_N/Mraw/Mnorm_mm']=[round(ln,3),round(lm_,3),round(lz,3)]; r['upperneck_width_N/Mraw/Mnorm_mm']=[round(wn,3),round(wm_,3),round(wz,3)]
        r['neck_base_vertices']=[left,right]
        out[tag]=r
    out['continuation_minChordJ_D']=min(l[3] for l in logD); out['continuation_minChordJ_M']=min(l[3] for l in logM)
    out['iters_D']=[(l[1],round(l[2],10)) for l in logD]; out['iters_M']=[(l[1],round(l[2],10)) for l in logM]
    np.savez(f'{sh}_new.npz',D=BD/1000,N=P/1000,M=BM/1000)
    if verbose: print(json.dumps(out,indent=1,default=float))
    return out
if __name__=="__main__":
    res=[run(s) for s in sys.argv[1:]]
    json.dump(res,open('asset_results_'+'_'.join(sys.argv[1:])+'.json','w'),indent=1,default=float)
