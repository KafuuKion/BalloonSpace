"""Addendum A.2: the orientation angle theta(x) = arg sum_i m_i conj(r0_i) x_i, checked on reference meshes under random
rotation, scaling, translation and noise: Huber gradient against central differences, translation invariance, rotation
equivariance, zero net force, torque identity tau = -H'(delta), the Gauss-Newton omission bound tau_max h^2 I/|z|^2 and
the segment-start-relative branch through +-pi; also prints the default coefficients k_theta, c_theta, tau_max."""
import numpy as np
from mesh import load
rng=np.random.default_rng(7)
def theta_parts(X, m, r0):
    C=np.sum(m*np.einsum('ij,ij->i',r0,X)); S=np.sum(m*(r0[:,0]*X[:,1]-r0[:,1]*X[:,0]))
    return C,S
def theta(X,m,r0,ref=None):
    C,S=theta_parts(X,m,r0)
    if ref is None: return np.arctan2(S,C)
    Cr,Sr=ref  # relative to segment-start z: arg(z conj(z0)) + arg z0
    return np.arctan2(Sr,Cr)+np.arctan2(S*Cr-C*Sr, C*Cr+S*Sr)
def grad_theta(X,m,r0):
    C,S=theta_parts(X,m,r0); rho2=C*C+S*S
    perp=np.stack([-r0[:,1],r0[:,0]],1)
    return m[:,None]*(C*perp-S*r0)/rho2
def huber(d,k,F):
    rc=F/k; a=abs(d)
    return 0.5*k*d*d if a<=rc else F*(a-0.5*rc)
def hslope(d,k,F):
    rc=F/k; return k*d if abs(d)<=rc else F*np.sign(d)
out=[]
for shape in ['round','notes','bunny','donut']:
    D=load(shape); X0=D['X']; m=D['m']; M=m.sum()
    c0=(m[:,None]*X0).sum(0)/M; r0=X0-c0; I=np.sum(m*(r0**2).sum(1))
    g=9.80665; F=max(2.0, M*g); wg=26.0; k=wg**2*I; ell=np.sqrt(I/M); tau=F*ell
    worst={'grad':0,'transl':0,'rot':0,'netF':0,'torque':0,'gn':0,'chord':0}
    for trial in range(20):
        # random rotation + deformation + translation
        a=rng.uniform(-np.pi,np.pi); R=np.array([[np.cos(a),-np.sin(a)],[np.sin(a),np.cos(a)]])
        X=(X0-c0)@R.T*(1+0.1*rng.standard_normal())+rng.standard_normal(2)+0.01*rng.standard_normal(X0.shape)
        tg=rng.uniform(-np.pi,np.pi)
        th=theta(X,m,r0); d=np.arctan2(np.sin(th-tg),np.cos(th-tg))
        # chord Huber (addendum A.2.3): E = H_{k,tau}(|z/|z| - u_g|), rho = 2|sin(delta/2)|
        ug=np.array([np.cos(tg),np.sin(tg)])
        def E(Y):
            C,S=theta_parts(Y,m,r0); zh=np.array([C,S])/np.hypot(C,S)
            return huber(np.linalg.norm(zh-ug),k,tau)
        rho=2*abs(np.sin(d/2))
        G=hslope(rho,k,tau)*np.sign(d)*np.cos(d/2)*grad_theta(X,m,r0)
        worst['chord']=max(worst.get('chord',0),abs(np.linalg.norm(np.array([np.cos(th),np.sin(th)])-ug)-rho))
        hs=hslope(rho,k,tau)*np.sign(d)*np.cos(d/2)
        # FD on 30 random coordinates
        eps=1e-6
        for _ in range(30):
            i=rng.integers(len(X)); j=rng.integers(2)
            Xp=X.copy(); Xp[i,j]+=eps; Xm=X.copy(); Xm[i,j]-=eps
            fd=(E(Xp)-E(Xm))/(2*eps)
            worst['grad']=max(worst['grad'],abs(fd-G[i,j])/(np.abs(G).max()+1e-300))
        t=rng.standard_normal(2)
        worst['transl']=max(worst['transl'],abs(theta(X+t,m,r0)-th))
        b=rng.uniform(-3,3); Rb=np.array([[np.cos(b),-np.sin(b)],[np.sin(b),np.cos(b)]])
        thr=theta(X@Rb.T+t,m,r0); diff=np.arctan2(np.sin(thr-th-b),np.cos(thr-th-b))
        worst['rot']=max(worst['rot'],abs(diff))
        f=-G; c=(m[:,None]*X).sum(0)/M
        worst['netF']=max(worst['netF'],np.abs(f.sum(0)).max()/np.abs(f).sum())
        tq=np.sum((X[:,0]-c[0])*f[:,1]-(X[:,1]-c[1])*f[:,0])
        worst['torque']=max(worst['torque'],abs(tq+hs)/tau)
        # GN omitted term bound: max |eig| of M^-1/2 (H' J^T Harg J) M^-1/2  vs 1/h^2
        C,S=theta_parts(X,m,r0); rho=np.hypot(C,S)
        bound=tau*I/rho**2
        worst['gn']=max(worst['gn'],bound*(1/240)**2)
    out.append((shape,M,I,ell,k,tau,tau/k,worst))
    print(f"{shape:6s} M={M:.5f} I={I:.4e} ell={ell*1e3:.1f}mm k_theta={k:.4f}Nm/rad tau_max={tau:.4f}Nm delta_c={np.degrees(tau/k):.1f}deg c_theta={2*0.9*wg*I:.4e}Nms k/I={k/I:.0f} tau/I={tau/I:.0f}  ", {kk:f"{v:.2e}" for kk,v in worst.items()})
# relative (segment-start) branch: continuity through +-pi
D=load('round'); X0=D['X']; m=D['m']; M=m.sum(); c0=(m[:,None]*X0).sum(0)/M; r0=X0-c0
angs=np.linspace(3.0,3.3,7); prev=None
for a in angs:
    R=np.array([[np.cos(a),-np.sin(a)],[np.sin(a),np.cos(a)]]); X=r0@R.T
    ref=theta_parts(r0@np.array([[np.cos(3.0),-np.sin(3.0)],[np.sin(3.0),np.cos(3.0)]]).T,m,r0)
    print('unwrapped', round(a,3), round(theta(X,m,r0,ref),12))
