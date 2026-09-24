import numpy as np
rng=np.random.default_rng(1)
def D(x,x0,n,a,h,lam,kt,u=np.zeros(2)):
    t=np.array([-n[1],n[0]]); r=x-x0-u*h; sn=r@n; st=r@t
    phi=max(sn,0)**3+lam*max(-sn,0)**3
    return a/(3*h*h)*(phi+kt*abs(st)**3)
def G(x,x0,n,a,h,lam,kt,u=np.zeros(2)):
    t=np.array([-n[1],n[0]]); r=x-x0-u*h; sn=r@n; st=r@t; w=1 if sn>0 else lam
    return a/h**2*(w*abs(sn)*sn*n+kt*abs(st)*st*t)
def H(x,x0,n,a,h,lam,kt,u=np.zeros(2)):
    t=np.array([-n[1],n[0]]); r=x-x0-u*h; sn=r@n; st=r@t; w=1 if sn>0 else lam
    return a/h**2*(2*w*abs(sn)*np.outer(n,n)+2*kt*abs(st)*np.outer(t,t))
h=1/240; worst=0
for lam in [0,0.4,1]:
  for _ in range(200):
    th=rng.uniform(0,2*np.pi); n=np.array([np.cos(th),np.sin(th)]); a=rng.uniform(1e-4,1e-2)
    x0=rng.normal(size=2)*0.1; x=x0+rng.normal(size=2)*1e-2; u=rng.normal(size=2)*0.5
    e=1e-7
    g=np.array([(D(x+e*np.eye(2)[k],x0,n,a,h,lam,0.02,u)-D(x-e*np.eye(2)[k],x0,n,a,h,lam,0.02,u))/(2*e) for k in range(2)])
    Hn=np.array([(G(x+e*np.eye(2)[k],x0,n,a,h,lam,0.02,u)-G(x-e*np.eye(2)[k],x0,n,a,h,lam,0.02,u))/(2*e) for k in range(2)])
    ga=G(x,x0,n,a,h,lam,0.02,u); Ha=H(x,x0,n,a,h,lam,0.02,u)
    worst=max(worst,np.abs(g-ga).max()/np.abs(ga).max(),np.abs(Hn-Ha).max()/np.abs(Ha).max())
    r=x-x0-u*h; assert abs(ga@r-3*D(x,x0,n,a,h,lam,0.02,u))<=1e-10*abs(ga@r)+1e-300
print('worst rel',worst)
# discrete 72-dir quadrature error for |cos|^3
for N in [72,360]:
    errs=[abs(np.mean(np.abs(np.cos(np.linspace(0,2*np.pi,N,endpoint=False)+p))**3)/(4/(3*np.pi))-1) for p in rng.uniform(0,1,50)]
    print(N,max(errs))
