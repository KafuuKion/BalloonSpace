from run4 import *
import numpy as np
shapes=['round','notes','donut','heart','bunny','treble','rabbit-cookie']
for s in shapes:
    try: g=load(s)
    except Exception as e: print(s,'skip',e); continue
    lam=1.0; kt=0.02
    Pout=sum(e[2] for e in g['edges'] if e[4]=='outer')
    beta=g['C']/(Pout*4/(3*np.pi)*((1+lam)/2+kt))
    X=g['X']; m=g['m']; M=m.sum(); xc=(m[:,None]*X).sum(0)/M
    I=(m*((X-xc)**2).sum(1)).sum()
    arms=[];alphas=[];coef=[]
    for th in np.linspace(0,2*np.pi,72,endpoint=False):
        u=np.array([np.cos(th),np.sin(th)])
        V=np.tile(u,(len(X),1))
        f,P=edge_force(g,V,beta,lam,0.0,kt)
        F=f.sum(0); r=X-xc; tau=(r[:,0]*f[:,1]-r[:,1]*f[:,0]).sum()
        arms.append(abs(tau)/np.linalg.norm(F)); alphas.append(abs(tau)/I); coef.append(-F@u/g['C'])
    print(f"{s:14s} meanCoef={np.mean(coef):.4f} range=[{min(coef):.2f},{max(coef):.2f}] armMax={1e3*max(arms):.1f}mm alphaMax@1m/s={max(alphas):.2f}rad/s^2 I={I:.3e}")
