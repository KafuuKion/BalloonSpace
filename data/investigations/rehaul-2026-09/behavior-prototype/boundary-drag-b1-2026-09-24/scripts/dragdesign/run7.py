from fem import *
from run4 import betas, edge_force
import numpy as np
print("== 5. deflated/max perimeter ratio (edge-model total drag scales with it; 270 keeps C fixed)")
for s in ['round','notes','donut','treble']:
    gn=load(s); P=lambda g: sum(e[2] for e in g['edges'] if e[4]=='outer')
    gd=load(s,'deflated'); gm=load(s,'max')
    # min edge length in deflated
    Ld=min(e[2] for e in gd['edges']); Ln=min(e[2] for e in gn['edges'])
    print(f"{s:7s} P_def/P_norm={P(gd)/P(gn):.3f} P_max/P_norm={P(gm)/P(gn):.3f} minEdge def={Ld*1e3:.2f}mm norm={Ln*1e3:.2f}mm")
print("== 6. implicit-step conditioning: max over boundary vertices of drag Hessian / inertia Hessian = sum_e beta L_e |v_n| h / m_i  (h=1/240)")
h=1/240
for s in ['round','notes']:
    g=load(s); b=betas(g,1.0); m=g['m']; M=g['M']; Kd=np.diag(stiffness(g))
    acc=np.zeros(len(m))
    for (i,j,L,nn,kind) in g['edges']:
        if kind!='outer': continue
        acc[i]+=b*0.5*L*2; acc[j]+=b*0.5*L*2   # 2|s|/h^2 * (L/2) beta, per unit |v|
    for rho_ratio,v,label in [(1,1,'air 1m/s'),(1,5,'air 5m/s'),(829,1,'water 1m/s'),(829,3,'water 3m/s')]:
        dh=(acc*rho_ratio*v/h)[:g['nb']]; ine=(m/h**2)[:g['nb']]; kd=np.maximum(Kd[0::2],Kd[1::2])[:g['nb']]
        r=dh/ine; r270=2*g['C']*rho_ratio*v*h/M
        print(f"  {s:6s} {label:11s} drag/inertia max={r.max():.2e} median={np.median(r):.2e} (270 uniform {r270:.2e}); drag/(inertia+material diag) max={(dh/(ine+kd)).max():.2e}")
print("== 7. finite-difference check of D_e(x) = sum_k beta L0/2 * phi_lam(n0.(x_k-x_k0-u h))/(3h^2)")
rng=np.random.default_rng(1)
for lam in [1.0,0.0,0.4]:
    n0=np.array([0.6,0.8]); L0=0.02; beta=0.05; hh=1/240; u=np.array([0.3,-0.1])
    def phi(s): return s**3 if s>0 else lam*(-s)**3
    def dphi(s): return 3*s*s if s>0 else -3*lam*s*s
    def ddphi(s): return 6*s if s>0 else -6*lam*s
    x0=rng.normal(size=4)*0.01
    def D(x): return sum(beta*L0/2*phi(n0@(x[2*k:2*k+2]-x0[2*k:2*k+2]-u*hh))/(3*hh*hh) for k in range(2))
    def G(x):
        gg=np.zeros(4)
        for k in range(2):
            s=n0@(x[2*k:2*k+2]-x0[2*k:2*k+2]-u*hh); gg[2*k:2*k+2]=beta*L0/2*dphi(s)/(3*hh*hh)*n0
        return gg
    def H(x):
        HH=np.zeros((4,4))
        for k in range(2):
            s=n0@(x[2*k:2*k+2]-x0[2*k:2*k+2]-u*hh); HH[2*k:2*k+2,2*k:2*k+2]=beta*L0/2*ddphi(s)/(3*hh*hh)*np.outer(n0,n0)
        return HH
    worst=0
    for trial in range(20):
        x=x0+np.tile(u*hh,2)+rng.normal(size=4)*0.004*(10**rng.uniform(-2,0))
        e=1e-10; gfd=np.array([(D(x+e*np.eye(4)[a])-D(x-e*np.eye(4)[a]))/(2*e) for a in range(4)])
        hfd=np.array([(G(x+e*np.eye(4)[a])-G(x-e*np.eye(4)[a]))/(2*e) for a in range(4)])
        worst=max(worst,np.abs(gfd-G(x)).max()/max(np.abs(G(x)).max(),1e-30),np.abs(hfd-H(x)).max()/max(np.abs(H(x)).max(),1e-30))
        # discrete work: -grad.(x-x0-u h) <= 0 and grad.d >= 3D
        d=x-x0-np.tile(u*hh,2); assert G(x)@d>=3*D(x)-1e-15 and D(x)>=0
        assert np.all(np.linalg.eigvalsh(H(x))>=-1e-12)
    print(f"  lam={lam}: max rel FD err {worst:.2e}; D>=0, grad.d=3D>=0, Hessian PSD on 20 random points")
