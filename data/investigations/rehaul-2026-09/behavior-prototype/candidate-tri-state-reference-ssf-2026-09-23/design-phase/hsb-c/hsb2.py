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
RHO_H=float(sys.argv[1]) if len(sys.argv)>1 else 0.75   # hole area ratio max/normal (global default)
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

def run(sh, rho_h=RHO_H, verbose=True):
    d,kf=load(sh); n=d['vertexCount']; loops=d['loops']; P=kf['standard']
    T=np.array(d['interior']['triangles']); M=mvc_matrix(d,n)
    ip=np.array([[p['x'],p['y']] for p in d['interior']['interiorPoints']]); V=np.vstack([P,ip])
    outerL=loops[0]; outer=list(range(outerL['start'],outerL['start']+outerL['count']))
    orient=np.sign(sarea(P,outer))
    noz=[t for t in d['throats'] if t['isNozzle']][0]; root=(noz['vertexIDs'][0],noz['vertexIDs'][-1])
    lips=tuple(d['nozzle']['lips']); knot=tuple(d['nozzle']['knot']); six=set(d['nozzle']['vertices'])
    rootW=np.linalg.norm(P[root[0]]-P[root[1]])
    # ---- neck ramp: walk k steps from the root pair on both sides; ramp ends at first k where
    # s0*|A_k-B_k| >= TAU*s_n*rootW (body at least TAU x neck width where it joins the neck, in that state)
    cnt=outerL['count']
    def ramp(s0):
        wb=np.zeros(n)
        for v in six: wb[v]=1.0
        arcA=[0.0]; arcB=[0.0]; k=0
        while True:
            k+=1; A=(root[1]+k)%cnt; B=(root[0]-k)%cnt
            arcA.append(arcA[-1]+np.linalg.norm(P[A]-P[(A-1)%cnt])); arcB.append(arcB[-1]+np.linalg.norm(P[B]-P[(B+1)%cnt]))
            if s0*np.linalg.norm(P[A]-P[B])>=TAU*1.0*rootW or k>cnt//4: break
        for j in range(1,k):
            for arc,v in ((arcA,(root[1]+j)%cnt),(arcB,(root[0]-j)%cnt)):
                s=arc[j]/arc[k]; wb[v]=1-(3*s*s-2*s**3)
        A=(root[1]+k)%cnt; B=(root[0]-k)%cnt
        return wb,0.5*(P[A]+P[B]),dict(k=k,A=A,B=B,arcA_mm=arcA[k]*1e3,arcB_mm=arcB[k]*1e3,pairN_mm=np.linalg.norm(P[A]-P[B])*1e3)
    L=cotan_L(V,T)
    feats=[]   # (weight over all nodes, anchor, kind)
    wn=harmonic(L,n,wb); feats.append(('nozzle',wn,c_n))
    for L_ in loops[1:]:
        ids=list(range(L_['start'],L_['start']+L_['count'])); b=np.zeros(n); b[ids]=1
        q=P[ids]; A=sarea(P,ids); cx=np.sum((q[:,0]+np.roll(q[:,0],-1))*(q[:,0]*np.roll(q[:,1],-1)-np.roll(q[:,0],-1)*q[:,1]))/(6*A)
        cy=np.sum((q[:,1]+np.roll(q[:,1],-1))*(q[:,0]*np.roll(q[:,1],-1)-np.roll(q[:,0],-1)*q[:,1]))/(6*A)
        feats.append(('hole',harmonic(L,n,b),np.array([cx,cy])))
    c0=V.mean(0)
    def net(X):
        o=abs(sarea(X,outer)); h=sum(abs(sarea(X,list(range(l['start'],l['start']+l['count'])))) for l in loops[1:]); return o-h,h
    def apply(s0,sfeat):
        X=c0+s0*(V-c0)
        for (kind,w,c),s in zip(feats,sfeat): X=X+w[:,None]*(s-s0)*(V-c)
        return X
    lam_std=d['chambers'][0]['lambdaStd']; lam_max=d['lambdaMax']
    An,Hn=net(P)
    targetM=(0.985*lam_max/lam_std)**2
    kh=np.sqrt(rho_h); sN=1.0
    def sf(s0,which):
        out=[]
        for kind,_,_ in feats:
            if kind=='nozzle': out.append(sN)
            else: out.append(kh if which=='M' else s0)
        return out
    lo,hi=1.0,2.0
    for _ in range(60):
        mid=0.5*(lo+hi); Xm=apply(mid,sf(mid,'M'))
        if net(Xm[:n])[0]/An<targetM: lo=mid
        else: hi=mid
    s0M=0.5*(lo+hi); s0D=1/lam_std
    XM=apply(s0M,sf(s0M,'M')); XD=apply(s0D,sf(s0D,'D'))
    res=dict(shape=sh,rootW_mm=rootW*1e3,sides=[{k:(v*1e3 if 'Len' in k else v) for k,v in s.items()} for s in sides],
             s0M=s0M,s0D=s0D,wn_range=(float(wn.min()),float(wn.max())))
    for tag,X in (('D',XD),('M',XM)):
        B=X[:n]; Mat=np.vstack([B,M@B])   # runtime (AssetAdapter) interior = MVC of boundary
        Fdiff=np.max(np.linalg.norm(Mat[n:]-X[n:],axis=1))*1e3
        ta=np.array([0.5*cross2(Mat[b]-Mat[a],Mat[c]-Mat[a]) for a,b,c in T])
        taF=np.array([0.5*cross2(X[b]-X[a],X[c]-X[a]) for a,b,c in T])
        A,H=net(B)
        g,gnn,cr=min_gap(B,loops,d['nozzle']['vertices'])
        from measure_helpers import gap as gapsep
        g5=gapsep(B,loops,5)[0]
        rm=lambda pr:(B[pr[0]]+B[pr[1]])/2
        # 269-normalised material metric (max only)
        k269=np.sqrt(An/A) if tag=='M' else 1.0
        res[tag]=dict(netRatio=A/An,holeRatio=(H/Hn if Hn>0 else None),minTri_mm2=ta.min()*1e6,nNeg=int((ta<=0).sum()),
            minTriFormula_mm2=taF.min()*1e6,mvcVsFormula_mm=Fdiff,crossings=cr,gap_mm=g[0]*1e3,gap5_mm=g5*1e3,
            rootW=np.linalg.norm(B[root[0]]-B[root[1]])*1e3,lipW=np.linalg.norm(B[lips[0]]-B[lips[1]])*1e3,
            knotW=np.linalg.norm(B[knot[0]]-B[knot[1]])*1e3,axial=np.linalg.norm(rm(lips)-rm(root))*1e3,
            shoulderToLip=np.linalg.norm(rm(lips)-0.5*(B[sides[0]['shoulder']]+B[sides[1]['shoulder']]))*1e3,
            shoulderW=np.linalg.norm(B[sides[0]['shoulder']]-B[sides[1]['shoulder']])*1e3, k269=k269)
        res[tag+'_mat']=Mat
    B=P; rm=lambda pr:(B[pr[0]]+B[pr[1]])/2
    res['N']=dict(rootW=rootW*1e3,lipW=np.linalg.norm(B[lips[0]]-B[lips[1]])*1e3,knotW=np.linalg.norm(B[knot[0]]-B[knot[1]])*1e3,
        axial=np.linalg.norm(rm(lips)-rm(root))*1e3,shoulderToLip=np.linalg.norm(rm(lips)-0.5*(B[sides[0]['shoulder']]+B[sides[1]['shoulder']]))*1e3,
        shoulderW=np.linalg.norm(B[sides[0]['shoulder']]-B[sides[1]['shoulder']])*1e3)
    MatN=np.vstack([P,M@P])
    res['pathMin_DN_mm2']=min(seg_positive(res['D_mat'],MatN,t) for t in T)*1e6
    res['pathMin_NM_mm2']=min(seg_positive(MatN,res['M_mat'],t) for t in T)*1e6
    # replay: 21 fill samples, crossings at each
    worst=0
    for f in np.linspace(0,1,21):
        Xf=(1-2*f)*res['D_mat']+2*f*MatN if f<=0.5 else (2-2*f)*MatN+(2*f-1)*res['M_mat']
        _,_,cr=min_gap(Xf[:n],loops,d['nozzle']['vertices']); worst=max(worst,cr)
    res['replayMaxCrossings']=worst
    # body shape recognisability: similarity residual of vertices with w_nozzle<0.01 (and hole weight small for M)
    from measure_helpers import simfit
    far=[i for i in range(n) if wn[i]<1e-3 and all(f[1][i]<1e-3 for f in feats[1:])]
    for tag in 'DM':
        s,r=simfit(P[far],res[tag+'_mat'][far]); res[tag]['bodySimScale']=s; res[tag]['bodySimRMS_mm']=r*1e3
    if verbose:
        pr={k:v for k,v in res.items() if not k.endswith('_mat')}
        print(json.dumps(pr,indent=0,default=lambda o: float(o) if isinstance(o,(np.floating,)) else str(o)))
    return res

if __name__=='__main__':
    shapes=sys.argv[2:] or ['treble','notes','bunny','donut','round','heart','rabbit-cookie']
    out={}
    for sh in shapes:
        r=run(sh); out[sh]={k:v for k,v in r.items() if not k.endswith('_mat')}
    json.dump(out,open(f"{__import__('os').environ['TMPDIR']}/hsb-c/results_rho{RHO_H}.json",'w'),indent=1,default=float)
