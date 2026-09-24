import sys, numpy as np
sys.path.insert(0,'/var/folders/61/xkzbh2bd0v7_m0vjv_cr0q940000gr/T/dragdesign')
from mesh import load
from chk import forces
lam=1.0;kt=0.02
for s in ['round','notes','bunny']:
    g=load(s); X=g['X']; m=g['m']; M=m.sum(); xc=(m[:,None]*X).sum(0)/M; r=X-xc
    Pout=sum(e[2] for e in g['edges'] if e[4]=='outer'); beta=g['C']/(Pout*4/(3*np.pi)*((1+lam)/2+kt))
    I=(m*(r**2).sum(1)).sum()
    def tau(th,om=0.0,V=1.0):
        u=np.array([np.cos(th),np.sin(th)]); Vv=V*u+om*np.stack([-r[:,1],r[:,0]],1)
        f=forces(g,Vv,beta); return (r[:,0]*f[:,1]-r[:,1]*f[:,0]).sum()
    ths=np.linspace(0,2*np.pi,721)
    T=np.array([tau(t) for t in ths])
    # stable equilibria: tau crosses zero with dtau/dtheta_body... body rotation by +phi equals flow rotating by -phi
    # torque on body when flow direction th: rotating body by +d == flow th-d. stable if d tau/d(body) <0 i.e. d tau/d th >0
    out=[]
    for k in range(len(ths)-1):
        if T[k]==0 or T[k]*T[k+1]<0:
            th=ths[k]; dT=(T[k+1]-T[k])/(ths[1]-ths[0])
            if dT>0:
                wn=np.sqrt(dT/I); c=-(tau(th,1e-3)-tau(th,-1e-3))/2e-3
                zeta=c/(2*np.sqrt(dT*I))
                out.append(f"th={np.degrees(th):.0f} wn={wn:.2f}rad/s zeta={zeta:.2f}")
    print(s, 'I',f"{I:.2e}", out)
