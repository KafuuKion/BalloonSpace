def run(sh, rho_h=0.75, tau=1.5, verbose=True):
    d,kf=load(sh); n=d['vertexCount']; loops=d['loops']; P=kf['standard']
    T=np.array(d['interior']['triangles']); M=mvc_matrix(d,n)
    ip=np.array([[p['x'],p['y']] for p in d['interior']['interiorPoints']]); V=np.vstack([P,ip])
    outerL=loops[0]; outer=list(range(outerL['start'],outerL['start']+outerL['count'])); cnt=outerL['count']
    noz=[t for t in d['throats'] if t['isNozzle']][0]; root=(noz['vertexIDs'][0],noz['vertexIDs'][-1])
    lips=tuple(d['nozzle']['lips']); knot=tuple(d['nozzle']['knot']); six=set(d['nozzle']['vertices'])
    rootW=np.linalg.norm(P[root[0]]-P[root[1]])
    pair=lambda k:((root[1]+k)%cnt,(root[0]-k)%cnt)
    def ramp(s0):
        wb=np.zeros(n)
        for v in six: wb[v]=1.0
        arcA=[0.0]; arcB=[0.0]; k=0
        while True:
            k+=1; A,B=pair(k)
            arcA.append(arcA[-1]+np.linalg.norm(P[A]-P[(A-1)%cnt])); arcB.append(arcB[-1]+np.linalg.norm(P[B]-P[(B+1)%cnt]))
            if s0*np.linalg.norm(P[A]-P[B])>=tau*rootW or k>cnt//4: break
        for j in range(1,k):
            A,B=pair(j)
            for arc,v in ((arcA,A),(arcB,B)):
                s=arc[j]/arc[k]; wb[v]=1-(3*s*s-2*s**3)
        A,B=pair(k)
        return wb,0.5*(P[A]+P[B]),dict(k=k,arc_mm=0.5*(arcA[k]+arcB[k])*1e3,pairN_mm=np.linalg.norm(P[A]-P[B])*1e3,capped=k>cnt//4)
    L=cotan_L(V,T)
    holes=[]
    for L_ in loops[1:]:
        ids=list(range(L_['start'],L_['start']+L_['count'])); b=np.zeros(n); b[ids]=1
        q=P[ids]; x,y=q[:,0],q[:,1]; cr=x*np.roll(y,-1)-np.roll(x,-1)*y; A=cr.sum()/2
        holes.append((harmonic(L,n,b),np.array([np.sum((x+np.roll(x,-1))*cr),np.sum((y+np.roll(y,-1))*cr)])/(6*A)))
    c0=V.mean(0)
    def net(X):
        o=abs(sarea(X,outer)); h=sum(abs(sarea(X,list(range(l['start'],l['start']+l['count'])))) for l in loops[1:]); return o-h,h
    lam_std=d['chambers'][0]['lambdaStd']; lam_max=d['lambdaMax']; An,Hn=net(P)
    targetM=(0.985*lam_max/lam_std)**2; kh=np.sqrt(rho_h); sN=1.0
    def build(s0,hole_s):
        wb,cn,info=ramp(s0); wn=harmonic(L,n,wb)
        X=c0+s0*(V-c0)+wn[:,None]*(sN-s0)*(V-cn)
        for (w,c) in holes: X=X+w[:,None]*(hole_s-s0)*(V-c)
        return X,wn,info
    lo,hi=1.0,2.0
    for _ in range(50):
        mid=0.5*(lo+hi); Xm,_,_=build(mid,kh)
        if net(Xm[:n])[0]/An<targetM: lo=mid
        else: hi=mid
    s0M=0.5*(lo+hi); s0D=1/lam_std
    XM,wnM,infoM=build(s0M,kh); XD,wnD,infoD=build(s0D,s0D)
    res=dict(shape=sh,rootW_mm=rootW*1e3,s0M=s0M,s0D=s0D,rampD=infoD,rampM=infoM,
             wnRange=(float(min(wnD.min(),wnM.min())),float(max(wnD.max(),wnM.max()))),
             holeW_range=[(float(w.min()),float(w.max())) for w,_ in holes])
    MatN=np.vstack([P,M@P]); mats={}
    def neck(B,info):
        A_,B_=pair(info['k']); rm=lambda pr:(B[pr[0]]+B[pr[1]])/2
        pinch=min(np.linalg.norm(B[pair(k)[0]]-B[pair(k)[1]]) for k in range(0,info['k']+1))
        return dict(rootW=np.linalg.norm(B[root[0]]-B[root[1]])*1e3,lipW=np.linalg.norm(B[lips[0]]-B[lips[1]])*1e3,
            knotW=np.linalg.norm(B[knot[0]]-B[knot[1]])*1e3,axial=np.linalg.norm(rm(lips)-rm(root))*1e3,
            joinToLip=np.linalg.norm(rm(lips)-0.5*(B[A_]+B[B_]))*1e3,joinW=np.linalg.norm(B[A_]-B[B_])*1e3,minPairToJoin=pinch*1e3)
    for tag,X,info in (('D',XD,infoD),('M',XM,infoM)):
        B=X[:n]; Mat=np.vstack([B,M@B]); mats[tag]=Mat
        ta=np.array([0.5*cross2(Mat[b]-Mat[a],Mat[c]-Mat[a]) for a,b,c in T])
        taF=np.array([0.5*cross2(X[b]-X[a],X[c]-X[a]) for a,b,c in T])
        A,H=net(B); g,gnn,cr=min_gap(B,loops,d['nozzle']['vertices']); g5=gapsep(B,loops,5)[0]
        r=dict(netRatio=A/An,holeRatio=(H/Hn if Hn>0 else None),minTri_mm2=ta.min()*1e6,nNeg=int((ta<=0).sum()),
            minTriFormula_mm2=taF.min()*1e6,nNegFormula=int((taF<=0).sum()),mvcVsFormula_mm=np.max(np.linalg.norm(Mat[n:]-X[n:],axis=1))*1e3,
            crossings=cr,gap_mm=g[0]*1e3,gap5_mm=g5*1e3,triRatioMin=float((ta/np.array([0.5*cross2(MatN[b]-MatN[a],MatN[c]-MatN[a]) for a,b,c in T])).min()),
            neck=neck(B,info),neckAtMjoin=neck(B,infoM))
        far=[i for i in range(n) if (wnD[i]<1e-3 and wnM[i]<1e-3) and all(w[i]<1e-3 for w,_ in holes)]
        s,rr=simfit(P[far],B[far]); r['bodySimScale']=s; r['bodySimRMS_mm']=rr*1e3; r['nFar']=len(far)
        if tag=='M':
            k=np.sqrt(An/A); r['neck269']={kk:(v*k) for kk,v in neck(B,infoM).items()}
        res[tag]=r
    res['N']=dict(neck=neck(P,infoD),neckAtMjoin=neck(P,infoM))
    res['pathMin_DN_mm2']=min(seg_positive(mats['D'],MatN,t) for t in T)*1e6
    res['pathMin_NM_mm2']=min(seg_positive(MatN,mats['M'],t) for t in T)*1e6
    worst=0; mono=True; prevA=None
    for f in np.linspace(0,1,21):
        Xf=(1-2*f)*mats['D']+2*f*MatN if f<=0.5 else (2-2*f)*MatN+(2*f-1)*mats['M']
        _,_,cr=min_gap(Xf[:n],loops,d['nozzle']['vertices']); worst=max(worst,cr)
        a_=net(Xf[:n])[0]
        if prevA is not None and a_<prevA: mono=False
        prevA=a_
    res['replay21_maxCrossings']=worst; res['replay_netAreaMonotone']=mono
    res['_mats']=mats; res['_P']=P; res['_n']=n; res['_T']=T; res['_loops']=loops
    return res
