import sys, numpy as np
sys.path.insert(0,'/var/folders/61/xkzbh2bd0v7_m0vjv_cr0q940000gr/T/dragdesign')
from mesh import load
lam=1.0; kt=0.02
def forces(g,V,beta,lam=1.0,kt=0.02,holes=False):
    f=np.zeros_like(g['X'])
    for (i,j,L,n,kind) in g['edges']:
        if kind!='outer' and not holes: continue
        t=np.array([-n[1],n[0]]); a=beta*L/2
        for k in (i,j):
            vn=V[k]@n; vt=V[k]@t; w=1.0 if vn>0 else lam
            f[k]+=-a*(w*abs(vn)*vn*n+kt*abs(vt)*vt*t)
    return f
res={}
for s in ['round','notes','donut','heart','bunny','treble','rabbit-cookie']:
    g=load(s); X=g['X']; m=g['m']; M=m.sum(); xc=(m[:,None]*X).sum(0)/M
    Pout=sum(e[2] for e in g['edges'] if e[4]=='outer')
    beta=g['C']/(Pout*4/(3*np.pi)*((1+lam)/2+kt))
    I=(m*((X-xc)**2).sum(1)).sum()
    coefs=[];arms=[]
    for N,off in [(72,0.0),(72,0.013)]:
        c=[]
        for th in np.linspace(0,2*np.pi,N,endpoint=False)+off:
            u=np.array([np.cos(th),np.sin(th)]); V=np.tile(u,(len(X),1))
            F=forces(g,V,beta).sum(0); c.append(-F@u/g['C'])
        coefs.append(np.mean(c))
    # -y fall coefficient, lift
    u=np.array([0,-1.0]); V=np.tile(u,(len(X),1)); f=forces(g,V,beta); F=f.sum(0)
    r=X-xc; tau=(r[:,0]*f[:,1]-r[:,1]*f[:,0]).sum()
    # odd check
    fm=forces(g,-V,beta)
    print(f"{s:14s} M={M:.4f} C={g['C']:.5f} C/M={g['C']/M:.3f} mean72-1={coefs[0]-1:.2e} mean72off-1={coefs[1]-1:.2e} coef(-y)={-F@u/g['C']:.3f} lift(-y)={F[0]/g['C']:.3f} tau(-y)={tau:.2e} odd={np.abs(fm+f).max():.1e} vt_term_share")
