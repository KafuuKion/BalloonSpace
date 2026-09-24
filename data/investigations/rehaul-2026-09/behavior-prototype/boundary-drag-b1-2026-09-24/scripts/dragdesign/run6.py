from fem import *
from run4 import betas, edge_force
import numpy as np
print("== 4. rectified net force from a zero-mean oscillation (boundary RMS 1 m/s), cycle-averaged, vs translational drag C*(1m/s)^2")
for s in ['round','notes','bunny']:
    g=load(s); K=stiffness(g); m2=np.repeat(g['m'],2); nb=g['nb']; M=g['M']
    Mi=1/np.sqrt(m2); w2,Q=np.linalg.eigh(Mi[:,None]*K*Mi[None,:])
    for k in [3,4,5]:
        phi=(Mi*Q[:,k]).reshape(-1,2); phi/=np.sqrt(np.mean((phi[:nb]**2).sum(1)))*1/np.sqrt(2)  # RMS over cycle = 1
        res=[]
        for lam in [0.0,0.5,1.0]:
            b=betas(g,lam); Fm=np.zeros(2)
            ts=np.linspace(0,2*np.pi,64,endpoint=False)
            for t in ts:
                f,_=edge_force(g,phi*np.sin(t),b,lam); Fm+=f.sum(0)/len(ts)
            res.append(f"lam={lam}: |Fmean|/C={np.linalg.norm(Fm)/g['C']:.3f} (a={np.linalg.norm(Fm)/M:.3f}m/s2)")
        c270=g['C']*g['m']/M; F2=np.zeros(2)
        for t in np.linspace(0,2*np.pi,64,endpoint=False):
            V=phi*np.sin(t); F2+=(-(c270*np.linalg.norm(V,axis=1))[:,None]*V).sum(0)/64
        print(f"{s:6s} mode{k}: "+"; ".join(res)+f"; 270: {np.linalg.norm(F2)/g['C']:.1e}")
