import json, sys, numpy as np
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

out={}
for sh in SHAPES:
    d=json.load(open(ROOT+sh+".balloonmesh"))
    kf={k:np.array([[p['x'],p['y']] for p in d['keyframes'][k]]) for k in ('deflated','standard','max')}
    loops=d['loops']; n=d['vertexCount']
    noz=[t for t in d['throats'] if t['isNozzle'] and t['name']==d['nozzle']['regionName']][0]
    root=(noz['vertexIDs'][0],noz['vertexIDs'][-1]); lip=tuple(d['nozzle']['lips']); knot=tuple(d['nozzle']['knot'])
    W=d['interior']['meanValueWeights']; tris=np.array(d['interior']['triangles'])
    ip_stored=np.array([[p['x'],p['y']] for p in d['interior']['interiorPoints']])
    def material(Pb):
        pts=[sum(w*Pb[i] for i,w in zip(m['indices'],m['weights'])) for m in W]
        return np.vstack([Pb,np.array(pts)])
    M={k:material(v) for k,v in kf.items()}
    rec={'n':n,'loops':[(L['kind'],L['count']) for L in loops],'chambers':[(c['name'],c['kind'],len(c['vertexIDs']),c.get('maxLambdaFraction'),c['lambdaStd']) for c in d['chambers']],
         'throats':[(t['name'],len(t['vertexIDs'])) for t in d['throats']],'interiorPts':len(W),'tris':len(tris),
         'root':root,'lip':lip,'knot':knot,'nozzleVerts':d['nozzle']['vertices'],
         'interiorStoredVsMVC_mm':float(np.max(np.linalg.norm(M['standard'][n:]-ip_stored,axis=1))*1000)}
    for k,P in kf.items():
        o=abs(sarea(P,list(range(loops[0]['start'],loops[0]['start']+loops[0]['count']))))
        h=sum(abs(sarea(P,list(range(L['start'],L['start']+L['count'])))) for L in loops[1:])
        Mk=M[k]; ta=np.array([0.5*cross2(Mk[b]-Mk[a],Mk[c]-Mk[a]) for a,b,c in tris])
        rm=lambda pr: (P[pr[0]]+P[pr[1]])/2
        rec[k]={'outer':o,'hole':h,'net':o-h,
                'rootW':float(np.linalg.norm(P[root[0]]-P[root[1]])),'lipW':float(np.linalg.norm(P[lip[0]]-P[lip[1]])),
                'knotW':float(np.linalg.norm(P[knot[0]]-P[knot[1]])),'axial':float(np.linalg.norm(rm(lip)-rm(root))),
                'minTri':float(ta.min()),'nNeg':int((ta<=0).sum()),'triSum':float(ta.sum())}
        if k!='standard':
            g,gnn,cr=min_gap(P,loops,d['nozzle']['vertices']); rec[k]['gap']=g[0]; rec[k]['gapPair']=g[1]; rec[k]['gapNonNozzle']=gnn[0]; rec[k]['gapNNPair']=gnn[1]; rec[k]['crossings']=cr
    g,gnn,cr=min_gap(kf['standard'],loops,d['nozzle']['vertices']); rec['standard']['gap']=g[0]; rec['standard']['gapPair']=g[1]; rec['standard']['gapNonNozzle']=gnn[0]; rec['standard']['gapNNPair']=gnn[1]; rec['standard']['crossings']=cr
    rec['pathMinTri_defl_norm']=float(min(seg_positive(M['deflated'],M['standard'],t) for t in tris))
    rec['pathMinTri_norm_max']=float(min(seg_positive(M['standard'],M['max'],t) for t in tris))
    # per-state rigid-free uniform scale fit of hole ring vs whole, deflated
    out[sh]=rec
json.dump(out,open("results.json","w"),indent=1,default=str)
for sh,r in out.items():
    D,N,X=r['deflated'],r['standard'],r['max']
    print(f"\n== {sh} n={r['n']} loops={r['loops']} chambers={r['chambers']} throats={r['throats']} interior={r['interiorPts']} tris={r['tris']} root={r['root']} knot={r['knot']} lip={r['lip']} storedVsMVC={r['interiorStoredVsMVC_mm']:.2e}mm")
    for k,S in (('defl',D),('norm',N),('max',X)):
        print(f" {k}: outer={S['outer']*1e6:.1f} hole={S['hole']*1e6:.1f} net={S['net']*1e6:.1f} mm2 | rootW={S['rootW']*1e3:.3f} lipW={S['lipW']*1e3:.3f} knotW={S['knotW']*1e3:.3f} axial={S['axial']*1e3:.3f} mm | minTri={S['minTri']*1e6:.4f}mm2 neg={S['nNeg']} triSum-net={(S['triSum']-S['net'])*1e6:.2e} | gap={S['gap']*1e3:.3f}mm {S['gapPair']} gapNonNoz={S['gapNonNozzle']*1e3:.3f} {S['gapNNPair']} cross={S['crossings']}")
    print(f" ratios: d/n net={D['net']/N['net']:.5f} m/n net={X['net']/N['net']:.5f} hole d/n={(D['hole']/N['hole'] if N['hole'] else float('nan')):.5f} hole m/n={(X['hole']/N['hole'] if N['hole'] else float('nan')):.5f} pathMinTri d->n={r['pathMinTri_defl_norm']*1e6:.4f} n->m={r['pathMinTri_norm_max']*1e6:.4f} mm2")
