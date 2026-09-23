# Harmonic Similarity Blend (HSB) feasibility experiment. Read-only on repo assets.
import json, sys, numpy as np
sys.path.insert(0,'/var/folders/61/xkzbh2bd0v7_m0vjv_cr0q940000gr/T/tri-state-brief')

ROOT="~/Documents/Dev/BalloonSpace/Resources/meshes/"
SHAPES=["round","treble","notes","bunny","donut","heart","rabbit-cookie"]

def sarea(P, ids):
    q=P[ids]; x,y=q[:,0],q[:,1]
    return 0.5*np.sum(x*np.roll(y,-1)-np.roll(x,-1)*y)

def seg_pt(p,a,b):
    ab=b-a; t=np.clip(np.dot(p-a,ab)/max(np.dot(ab,ab),1e-30),0,1); return np.linalg.norm(p-(a+t*ab))

def cross2(u,v): return u[0]*v[1]-u[1]*v[0]
def seg_cross(a,b,c,d):
    d1=cross2(d-c,a-c); d2=cross2(d-c,b-c); d3=cross2(b-a,c-a); d4=cross2(b-a,d-a)
    return ((d1>0)!=(d2>0)) and ((d3>0)!=(d4>0)) and d1*d2<0 and d3*d4<0

def min_gap(P, loops, nozzle):
    edges=[]
    for L in loops:
        s,c=L['start'],L['count']
        for k in range(c): edges.append((s+k, s+(k+1)%c))
    E=np.array(edges); best=(np.inf,None); bestNN=(np.inf,None); crossings=0
    A=P[E[:,0]]; B=P[E[:,1]]
    nz=set(nozzle)
    for i,(a,b) in enumerate(edges):
        for j in range(i+1,len(edges)):
            c,d=edges[j]
            if len({a,b,c,d})<4: continue
            if seg_cross(P[a],P[b],P[c],P[d]): crossings+=1; g=0.0
            else:
                g=min(seg_pt(P[a],P[c],P[d]),seg_pt(P[b],P[c],P[d]),seg_pt(P[c],P[a],P[b]),seg_pt(P[d],P[a],P[b]))
            if g<best[0]: best=(g,(a,b,c,d))
            if not ({a,b}<=nz and {c,d}<=nz) and g<bestNN[0]: bestNN=(g,(a,b,c,d))
    return best,bestNN,crossings

def seg_positive(Pf,Pt,t):
    i0,i1,i2=t
    e1=Pf[i1]-Pf[i0]; e2=Pf[i2]-Pf[i0]
    d0=Pt[i0]-Pf[i0]; de1=Pt[i1]-Pf[i1]-d0; de2=Pt[i2]-Pf[i2]-d0
    a=cross2(e1,e2); b=cross2(de1,e2)+cross2(e1,de2); c=cross2(de1,de2)
    m=min(a,a+b+c)
    if c>0:
        v=-b/(2*c)
        if 0<v<1: m=min(m,a+b*v+c*v*v)
    return 0.5*m   # min signed area along linear segment


ROOT="~/Documents/Dev/BalloonSpace/Resources/meshes/"

TAU=1.5   # global neck-join rule

def load(sh):
    d=json.load(open(ROOT+sh+".balloonmesh"))
    kf={k:np.array([[p['x'],p['y']] for p in d['keyframes'][k]]) for k in ('deflated','standard','max')}
    return d,kf

def mvc_matrix(d,n):
    W=d['interior']['meanValueWeights']; M=np.zeros((len(W),n))
    for i,m in enumerate(W): M[i,m['indices']]=m['weights']
    return M

def cotan_L(V,T):
    N=len(V); L=np.zeros((N,N))
    for t in T:
        for k in range(3):
            i,j,o=t[k],t[(k+1)%3],t[(k+2)%3]
            u=V[i]-V[o]; v=V[j]-V[o]; c=np.dot(u,v)/abs(cross2(u,v))
            L[i,j]-=0.5*c; L[j,i]-=0.5*c; L[i,i]+=0.5*c; L[j,j]+=0.5*c
    return L

def harmonic(L,n,bvals):
    N=L.shape[0]; I=np.arange(n,N); x=np.zeros(N); x[:n]=bvals
    x[I]=np.linalg.solve(L[np.ix_(I,I)],-L[np.ix_(I,np.arange(n))]@bvals); return x

def ray_chord(P,outer,i):
    # inward chord from outer vertex i (loop orientation-aware) to nearest non-adjacent boundary edge
    c=len(outer); a,b,cc=P[outer[(i-1)%c]],P[outer[i]],P[outer[(i+1)%c]]
    t=cc-a; t/=np.linalg.norm(t); nrm=np.array([-t[1],t[0]])  # left normal (CCW loop -> inward)
    best=np.inf
    for k in range(c):
        if k in ((i-1)%c,i,(i+1)%c) or (k+1)%c in ((i-1)%c,i,(i+1)%c): continue
        p,q=P[outer[k]],P[outer[(k+1)%c]]; e=q-p; den=cross2(nrm,e)
        if abs(den)<1e-18: continue
        w=p-b; s=cross2(w,e)/den; u=cross2(w,nrm)/den
        if s>0 and 0<=u<=1: best=min(best,s)
    return best

from measure_helpers import gap as gapsep, simfit
def run(sh, rho_h=0.75, tau=1.5, verbose=True, refit=False):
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
    u=np.array([d['nozzle']['axis']['x'],d['nozzle']['axis']['y']],float); u/=np.linalg.norm(u)
    plip=0.5*(P[lips[0]]+P[lips[1]])
    if np.dot(plip-P.mean(0),u)<0: u=-u            # u points from body toward knot
    xi=(plip-V)@u                                     # axial depth into the body from lip level
    kcore=0
    while np.linalg.norm(P[pair(kcore+1)[0]]-P[pair(kcore+1)[1]])<=1.3*rootW: kcore+=1
    xi1=max(xi[pair(kcore)[0]],xi[pair(kcore)[1]])
    lev=[];wid=[]
    for k in range(0,cnt//4):
        a_,b_=pair(k); lev.append(max(xi[a_],xi[b_])); wid.append(np.linalg.norm(P[a_]-P[b_]))
    lev=np.maximum.accumulate(np.array(lev)); wid=np.maximum.accumulate(np.array(wid))
    Wof=lambda x: np.interp(x,lev,wid)
    up=np.array([-u[1],u[0]])
    ss=lambda z: 3*z*z-2*z**3
    hmesh=1.6*np.mean([np.linalg.norm(P[(i+1)%cnt]-P[i]) for i in range(cnt)]); EXT=float(__import__('os').environ.get('EXT','0'))
    etasix=max(abs((P[i]-plip)@up) for i in six)
    def build(s0,hole_s,state):
        if state=='D':
            xs=np.linspace(0,lev[-1],6000); ok=rootW/Wof(xs)<=s0
            xic=xs[np.argmax(ok)] if ok.any() else lev[-1]
            # extend the transition to at least EXT*h (mesh spacing) with a smooth floor; width rule stays a lower bound
            L0=xic-xi1; Lt=max(L0,EXT*hmesh); xic=xi1+Lt
            alpha=lambda zeta: np.where(zeta>=Lt,1.0,np.maximum(np.clip(rootW/Wof(xic-zeta),s0,1.0),s0+(1-s0)*ss(np.clip(zeta/Lt,0,1))))
            eta_in=max(0.55*rootW/s0,1.1*etasix); eta_out=6.0*eta_in
        else:
            _,_,inf=ramp(s0); A,B=pair(inf['k']); xic=max(min(xi[A],xi[B]),xi1+1e-4)
            alpha=lambda zeta: s0+(1.0-s0)*ss(np.clip(zeta/(xic-xi1),0,1))
            eta_in=max(0.55*Wof(xic),1.1*etasix); eta_out=2.0*eta_in
        cn=plip-xic*u; z1=xic-xi1
        R=V-cn; zeta=R@u; eta=R@up
        zg=np.linspace(0,max(zeta.max(),z1)+1e-6,20001); ag=alpha(zg)-s0
        Ig=np.concatenate([[0],np.cumsum(0.5*(ag[1:]+ag[:-1])*np.diff(zg))])
        I=np.interp(np.maximum(zeta,0),zg,Ig)
        zt=np.clip((np.abs(eta)-eta_in)/(eta_out-eta_in),0,1); Th=1-ss(zt)
        dTh=-6*zt*(1-zt)/(eta_out-eta_in)*np.sign(eta)
        al=np.where(zeta>0,alpha(np.maximum(zeta,0)),s0)
        a=s0+Th*(al-s0)
        zp=np.where(zeta>0,s0*zeta+Th*I,s0*zeta); ep=a*eta
        Xs=(c0+s0*(cn-c0))+zp[:,None]*u+ep[:,None]*up
        X=Xs.copy()
        for (w,c) in holes: X=X+w[:,None]*(hole_s-s0)*(V-c)
        # analytic det of sweep at nodes: a*(a+eta*dTh*(al-s0)) - (dTh*I)*(alpha'*Th*eta)
        h=1e-6; dal=np.where(zeta>0,(alpha(np.maximum(zeta,0)+h)-alpha(np.maximum(zeta,0)-h))/(2*h),0)
        det=a*(a+eta*dTh*(al-s0))-(dTh*I)*(dal*Th*eta)
        wn=Th*(al-s0)/(1-s0) if state=='D' else Th*(al-s0)/(1-s0)
        info=dict(xic_mm=xic*1e3,xi1_mm=xi1*1e3,eta_in_mm=eta_in*1e3,eta_out_mm=eta_out*1e3,detSweepMin=float(det.min()),
                  overlapMax=float(max([np.max(np.abs(wn)*w) for w,_ in holes],default=0.0)),k=int(np.searchsorted(lev,xic)),
                  nBoundaryTouched=int(np.sum(np.abs(Xs[:n]-(c0+s0*(P-c0))).max(1)>1e-9)))
        return X,np.abs(wn),info
    lo,hi=1.0,2.0
    for _ in range(50):
        mid=0.5*(lo+hi); Xm,_,_=build(mid,kh,'M')
        if net(Xm[:n])[0]/An<targetM: lo=mid
        else: hi=mid
    s0M=0.5*(lo+hi); s0D=1/lam_std
    XM,wnM,infoM=build(s0M,kh,'M'); XD,wnD,infoD=build(s0D,s0D,'D')
    res=dict(shape=sh,rootW_mm=rootW*1e3,s0M=s0M,s0D=s0D,rampD=infoD,rampM=infoM,
             wnRange=(float(min(wnD.min(),wnM.min())),float(max(wnD.max(),wnM.max()))),
             holeW_range=[(float(w.min()),float(w.max())) for w,_ in holes])
    MatN=np.vstack([P,M@P]); mats={}
    def _noop(): pass
    def neck(B,info):
        A_,B_=pair(info['k']); rm=lambda pr:(B[pr[0]]+B[pr[1]])/2
        pinch=min(np.linalg.norm(B[pair(k)[0]]-B[pair(k)[1]]) for k in range(0,info['k']+1))
        return dict(rootW=np.linalg.norm(B[root[0]]-B[root[1]])*1e3,lipW=np.linalg.norm(B[lips[0]]-B[lips[1]])*1e3,
            knotW=np.linalg.norm(B[knot[0]]-B[knot[1]])*1e3,axial=np.linalg.norm(rm(lips)-rm(root))*1e3,
            joinToLip=np.linalg.norm(rm(lips)-0.5*(B[A_]+B[B_]))*1e3,joinW=np.linalg.norm(B[A_]-B[B_])*1e3,minPairToJoin=pinch*1e3)
    Wuse=M.copy(); refitInfo=None
    if refit:
        # min-norm correction so stored weights reproduce the map's interior exactly at D,N,M and keep partition of unity
        G=np.vstack([XD[:n].T,P.T,XM[:n].T,np.ones((1,n))])   # 7 x n
        Tgt=np.hstack([XD[n:],V[n:],XM[n:],np.ones((len(ip),1))])  # m x 7
        Res=Tgt-(M@G.T)
        Delta=Res@np.linalg.pinv(G.T)   # m x n : Delta G^T = Res
        Wuse=M+Delta
        refitInfo=dict(maxAbsDelta=float(np.abs(Delta).max()),maxAbsMVC=float(np.abs(M).max()),minW=float(Wuse.min()),
                       relFro=float(np.linalg.norm(Delta)/np.linalg.norm(M)),reproErr_mm=float(np.abs(Wuse@G.T-Tgt).max()*1e3))
    res['refit']=refitInfo
    for tag,X,info in (('D',XD,infoD),('M',XM,infoM)):
        B=X[:n]; Mat=np.vstack([B,Wuse@B]); mats[tag]=Mat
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
    res['_holes']=holes; res['_V']=V; res['_kh']=kh;
    res['_mats']=mats; res['_P']=P; res['_n']=n; res['_T']=T; res['_loops']=loops
    return res

if __name__=='__main__':
    rho=float(sys.argv[1]); tau=float(sys.argv[2]); shapes=sys.argv[3:] or ['treble','notes','bunny','donut','round','heart','rabbit-cookie']
    out={}
    for sh in shapes:
        r=run(sh,rho,tau,refit=bool(int(__import__('os').environ.get('REFIT','0')))); o={k:v for k,v in r.items() if not k.startswith('_')}; out[sh]=o
        print(json.dumps(o,default=float))
    json.dump(out,open(f"{__import__('os').environ['TMPDIR']}/hsb-c/results_rho{rho}_tau{tau}.json",'w'),indent=1,default=float)
