import sys, numpy as np
sys.path.insert(0,'/var/folders/61/xkzbh2bd0v7_m0vjv_cr0q940000gr/T/dragdesign')
from fem import *
from chk import forces
# bunny: cycle-mean torque about mass centroid from zero-mean modal oscillation (boundary RMS vr), lam=0 vs 1,
# vs rigid-spin damping torque at 1 deg/s; implied spin-rate change if the mode persisted for t_eff seconds
for s in ['bunny','notes']:
    g=load(s); K=stiffness(g); m2=np.repeat(g['m'],2); nb=g['nb']; M=g['M']; X=g['X']; m=g['m']
    xc=(m[:,None]*X).sum(0)/M; r=X-xc; I=(m*(r**2).sum(1)).sum()
    Pout=sum(e[2] for e in g['edges'] if e[4]=='outer')
    Mi=1/np.sqrt(m2); w2,Q=np.linalg.eigh(Mi[:,None]*K*Mi[None,:])
    def tq(f): return (r[:,0]*f[:,1]-r[:,1]*f[:,0]).sum()
    for lam in [1.0]:
        beta=g['C']/(Pout*4/(3*np.pi)*((1+lam)/2+0.02))
        om=np.radians(1.0); Vs=om*np.stack([-r[:,1],r[:,0]],1)
        print(s,'I',f'{I:.3e}','rigid 1deg/s damping torque',f'{tq(forces(g,Vs,beta,lam=lam)):.2e}')
    vr=0.1
    for k in [3,4,5,6,7,8]:
        phi=(Mi*Q[:,k]).reshape(-1,2); phi/=np.sqrt(np.mean((phi[:nb]**2).sum(1)))/np.sqrt(2); phi*=vr
        out=[]
        for lam in [0.0,1.0]:
            beta=g['C']/(Pout*4/(3*np.pi)*((1+lam)/2+0.02)); T=0
            for t in np.linspace(0,2*np.pi,64,endpoint=False): T+=tq(forces(g,phi*np.sin(t),beta,lam=lam))/64
            out.append(f"lam={lam:.0f}: tau={T:+.2e} dω/dt={np.degrees(T/I):+.3f}deg/s2")
        print(f"  mode{k} f={np.sqrt(max(w2[k],0))/2/np.pi:.2f}Hz vrms={vr}: "+'; '.join(out))
