from run4 import *
import numpy as np
for s in ['round','notes','bunny']:
    g=load(s); lam=1.0; kt=0.02
    Pout=sum(e[2] for e in g['edges'] if e[4]=='outer')
    beta=g['C']/(Pout*4/(3*np.pi)*((1+lam)/2+kt))
    X=g['X']; m=g['m']; M=m.sum(); xc=(m[:,None]*X).sum(0)/M; r=X-xc
    ths=np.linspace(0,2*np.pi,360,endpoint=False); taus=[]
    for th in ths:
        u=np.array([np.cos(th),np.sin(th)]); f,_=edge_force(g,np.tile(u,(len(X),1)),beta,lam,0.0,kt)
        taus.append((r[:,0]*f[:,1]-r[:,1]*f[:,0]).sum())
    taus=np.array(taus)
    # body rotating by +phi is equivalent to flow direction theta-phi in body frame: dtau/dphi = -dtau/dtheta
    # stable if dtau/dphi<0 i.e. dtau/dtheta>0 at zero crossing
    eq=[]
    for k in range(360):
        a,b=taus[k],taus[(k+1)%360]
        if a==0 or a*b<0:
            eq.append((np.degrees(ths[k]),'stable' if b>a else 'unstable'))
    # knot direction: nozzle vertex 0 relative to centroid
    kd=np.degrees(np.arctan2(*(X[0]-xc)[::-1]))
    print(s,'knot(v0) dir %.0f deg'%kd, 'flow dirs with zero torque:',[(round(a),t) for a,t in eq])
