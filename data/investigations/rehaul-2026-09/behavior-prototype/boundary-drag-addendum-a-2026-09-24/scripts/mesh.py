import json, numpy as np
import os
ROOT=os.path.abspath(os.path.join(os.path.dirname(os.path.abspath(__file__)), '../../../../../..'))
MASS=ROOT+'/data/investigations/rehaul-2026-09/behavior-prototype/world-contact-phase2-2026-09-23/mass/'
def cr2(a,b): return a[0]*b[1]-a[1]*b[0]
def load(shape, frame='standard'):
    d=json.load(open(f'{ROOT}/Resources/meshes/{shape}.balloonmesh'))
    b=np.array([[p['x'],p['y']] for p in d['keyframes'][frame]])
    pts=[b[i] for i in range(len(b))]
    for w in d['interior']['meanValueWeights']:
        pts.append(sum(b[i]*c for i,c in zip(w['indices'],w['weights'])))
    X=np.array(pts); T=np.array(d['interior']['triangles'])
    area=np.array([0.5*abs(cr2(X[t[1]]-X[t[0]],X[t[2]]-X[t[0]])) for t in T])
    mj=json.load(open(MASS+f'{shape}-standard-mass.json'))
    M=mj['inertial_mass_kg']; rho=mj['default_air_density_kg_m3']; A=mj['normal_net_area_m2']
    # masses from normal (standard) triangle shares
    Xn=X if frame=='standard' else load(shape)['X']
    an=np.array([0.5*abs(cr2(Xn[t[1]]-Xn[t[0]],Xn[t[2]]-Xn[t[0]])) for t in T])
    m=np.zeros(len(X))
    for t,a in zip(T,an):
        for i in t: m[i]+=M*a/(3*an.sum())
    # boundary edges with material-outward normals
    edges=[]
    for lp in d['loops']:
        idx=list(range(lp['start'],lp['start']+lp['count']))
        P=b[idx]; sa=0.5*np.sum(P[:,0]*np.roll(P[:,1],-1)-np.roll(P[:,0],-1)*P[:,1])
        s=np.sign(sa) if lp['kind']=='outer' else -np.sign(sa)
        for k in range(len(idx)):
            i,j=idx[k],idx[(k+1)%len(idx)]
            e=X[j]-X[i]; L=np.linalg.norm(e)
            n=s*np.array([e[1],-e[0]])/L
            edges.append((i,j,L,n,lp['kind']))
    C=0.5*rho*0.47*A
    return dict(X=X,T=T,m=m,M=M,C=C,A=A,rho=rho,edges=edges,nb=len(b),area=area,d=d)
