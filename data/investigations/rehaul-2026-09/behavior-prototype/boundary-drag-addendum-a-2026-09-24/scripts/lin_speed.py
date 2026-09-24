"""Addendum A (low-speed viscous BFD): along-velocity drag coefficient over C at 1 and 3 m/s (mean, min, max over 360
directions) and the -y terminal velocity and 1 m drop speed (rigid, no rotation) against decision 270, for (v_n, v_t)
candidates (review X1 adds the isotropic (0.003, 0.003)). Reference normal-state meshes and the phase-2 standard masses."""
import numpy as np, json
from mesh import load, MASS
lam, kt = 1.0, 0.02
g=9.80665
cands=[(0.0,0.0),(0.02,0.1),(0.02,0.2),(0.02,0.3),(0.0,0.2),(0.003,0.003)]
res={}
for shape in ['round','notes','donut','heart','bunny','treble','rabbit-cookie']:
    d=load(shape); X,m,M,C=d['X'],d['m'],d['M'],d['C']
    mj=json.load(open(f"{MASS}{shape}-standard-mass.json"))
    ratio=mj['weight_to_inertia_ratio']
    outer=[e for e in d['edges'] if e[4]=='outer']
    P=sum(e[2] for e in outer); beta=C/(P*(4/(3*np.pi))*((1+lam)/2+kt))
    phis=np.linspace(0,2*np.pi,360,endpoint=False)
    def coeffs(u):
        cub=0; ln=0; lt=0
        for (i,j,L,n,_) in outer:
            t=np.array([-n[1],n[0]]); c=n@u; s=t@u
            w=1.0 if c>0 else lam
            cub+=beta*L*(w*abs(c)**3+kt*abs(s)**3)   # force along -u per V^2 (two endpoints * L/2)
            ln+=beta*L*c*c; lt+=beta*L*s*s
        return cub/C, ln/C, lt/C
    tab=np.array([coeffs(np.array([np.cos(p),np.sin(p)])) for p in phis])
    down=coeffs(np.array([0.0,-1.0]))
    W=M*ratio*g
    out={}
    for vn,vt in cands:
        for V in (1.0,3.0):
            al=tab[:,0]+(vn*tab[:,1]+vt*tab[:,2])/V
            out[f"{vn},{vt},V{V}"]=(al.mean(),al.min(),al.max())
        # terminal velocity along -y: C*(a V^2 + (vn*ln+vt*lt) V) = W
        a=down[0]; b=vn*down[1]+vt*down[2]
        Vt=(-b+np.sqrt(b*b+4*a*W/C))/(2*a)
        V270=np.sqrt(W/C)
        # 1 m drop speed (rigid, no rotation) by integration
        def drop(a,b):
            v=0;x=0;dt=1e-4
            while x<1.0:
                acc=ratio*g - C*(a*v*v+b*v)/M
                v+=acc*dt; x+=v*dt
            return v
        out[f"{vn},{vt},term"]=(Vt, Vt/V270-1, drop(a,b)/drop(1.0,0.0)-1)
    res[shape]=out
    print(shape)
    for k,v in out.items(): print("  ",k, " ".join(f"{x:.4f}" for x in v))
import os
json.dump(res,open(os.path.join(os.path.dirname(os.path.abspath(__file__)),'lin_speed.json'),'w'),indent=1)
