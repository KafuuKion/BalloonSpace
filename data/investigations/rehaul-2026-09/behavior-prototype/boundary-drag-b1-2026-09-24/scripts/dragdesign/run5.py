from fem import *
from run4 import betas, edge_force
import numpy as np
print("== 2. rigid rotation damping torque at omega=1 rad/s (N m), 270 vs edge(lam=1) vs edge+kt=0.1")
for s in ['round','notes','heart','bunny','donut']:
    g=load(s); X=g['X']; m=g['m']; M=g['M']; c=(m[:,None]*X).sum(0)/M; r=X-c
    V=np.stack([-r[:,1],r[:,0]],1)
    c270=g['C']*m/M; f270=-(c270*np.linalg.norm(V,axis=1))[:,None]*V
    tq=lambda f: np.sum(r[:,0]*f[:,1]-r[:,1]*f[:,0])
    b=betas(g,1.0); fe,_=edge_force(g,V,b,1.0)
    # with tangential kt: renormalize beta so direction-avg total = C
    kt=0.1; b2=b/(1+kt); fe2,_=edge_force(g,V,b2,1.0,kt=kt)
    I=np.sum(m*(r**2).sum(1))
    print(f"{s:8s} I={I:.2e} tau270={tq(f270):.3e} tauEdge={tq(fe):.3e} ({tq(fe)/tq(f270):.3f}x) tauEdge+kt0.1={tq(fe2):.3e} ({tq(fe2)/tq(f270):.3f}x)")
print("== 3. deformation-mode dissipation: edge vs 270 vs 271, lowest elastic modes at boundary-RMS 1 m/s")
for s in ['round','notes']:
    g=load(s); K=stiffness(g); m2=np.repeat(g['m'],2); n=len(g['X']); nb=g['nb']
    Mi=1/np.sqrt(m2); A=Mi[:,None]*K*Mi[None,:]; w2,Q=np.linalg.eigh(A)
    b=betas(g,1.0); mu=20/np.sqrt(g['A']); tau=0.04
    for k in range(3,9):
        phi=(Mi*Q[:,k]).reshape(-1,2)
        V=phi/np.sqrt(np.mean((phi[:nb]**2).sum(1)))   # boundary RMS speed 1 m/s
        v=V.ravel()
        P270=np.sum(g['C']*g['m']/g['M']*np.linalg.norm(V,axis=1)**3)
        _,Pe=edge_force(g,V,b,1.0)
        P271=tau*v@K@v   # approx: 271 power = tau * vdot' K_mat vdot (upper bound, K includes area row)
        print(f"{s:6s} mode{k} f={np.sqrt(max(w2[k],0))/(2*np.pi):6.2f}Hz  P270={P270:.3e}W Pedge={Pe:.3e}W ratio={Pe/P270:.2f}  P271~{P271:.2e}W")
