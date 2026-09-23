import numpy as np, json
from ring import ring_mesh
from solver import Author, loop_area_grad
from mvc import mvc
from common import tri_area, chord_min
def run(R,a,rnet,rho,label,steps=20):
    X,T,nb,nt=ring_mesh(R,a); W=mvc(X[nb:],X[:nb],[(0,nt),(nt,nt)]); S=np.vstack([np.eye(nb),W]); XN=S@X[:nb]
    au=Author(XN,T,S,nb,[],None); oidx=np.arange(nt); hidx=np.arange(nt,2*nt)
    An=np.pi*(R*R-a*a); Ah=np.pi*a*a; b=X[:nb].copy(); A0=tri_area(XN,T); cm=np.inf
    for j in range(1,steps+1):
        t=j/steps; ell=np.full(len(T),0.5*np.log(1+t*(rnet-1)))
        au.shape_terms=[(hidx,X[hidx],np.sqrt(1+t*(rho-1)),1e2)]
        bp=b; b,E,it=au.solve(b,ell,[([oidx,hidx],[1,1],An*(1+t*(rnet-1)),1e3)],iters=3000)
        cm=min(cm,(chord_min(S@bp,S@b,T)/A0).min())
    Xf=S@b; ah=-loop_area_grad(b,hidx)[0]; ao=loop_area_grad(b,oidx)[0]
    r=dict(label=label,q0=a*a/(R*R-a*a),net=(ao-ah)/An,hole=ah/Ah,Jmin_end=float((tri_area(Xf,T)/A0).min()),Jmin_chordNM=float((chord_min(XN,Xf,T)/A0).min()),Jmin_continuation=float(cm),hole_closed=bool(ah<=0))
    print(json.dumps(r)); return r
R=1.0;a=np.sqrt(0.1/1.1)
res=[run(R,a,1.398079777,0.8,'q0=0.1 @Poisson closure'),run(R,a,1.7266,0.8,'q0=0.1 @1.7266'),run(R,a,5.0,0.8,'q0=0.1 @5x stress'),
run(153.341,14.990,1.726782,0.8,'treble ring'),run(158.148,40.480,1.725917,0.8,'donut ring')]
json.dump(res,open('ring2.json','w'),indent=1)
