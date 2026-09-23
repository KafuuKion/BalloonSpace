import numpy as np, json
from srcflow import hole_velocity, cross2, sarea, RHO_A, RHO_H
from check import tri_areas, seg_min
def analytic(R0,a0,smax,kappa):
    A0=np.pi*(R0**2-a0**2); a=a0*np.exp(-kappa*smax/2); R=np.sqrt(a**2+(R0**2-a0**2)*np.exp(smax))
    return dict(a=a,R=R,hole_ratio=(a/a0)**2,net_ratio=np.pi*(R**2-a**2)/A0,closed=bool(a<=0))
def discrete(R0,a0,smax,kappa,nt=96,nr=12,steps=240):
    th=np.linspace(0,2*np.pi,nt,endpoint=False)
    rs=a0*(R0/a0)**np.linspace(0,1,nr+1)
    P=np.array([[r*np.cos(t+ (i%2)*np.pi/nt),r*np.sin(t+(i%2)*np.pi/nt)] for i,r in enumerate(rs) for t in th])
    T=[]
    for i in range(nr):
        for j in range(nt):
            a=i*nt+j; b=i*nt+(j+1)%nt; c=(i+1)*nt+j; d=(i+1)*nt+(j+1)%nt
            if i%2==0: T+= [[a,b,c],[b,d,c]]
            else: T+= [[a,b,d],[a,d,c]]
    T=np.array(T); ar=tri_areas(P,T); T[ar<0]=T[ar<0][:,[0,2,1]]
    hole=np.arange(nt)[::-1]  # ring 0
    c=np.zeros(2)
    def vel(X): return 0.5*(X-c)+hole_velocity(X,X[hole],-(1+kappa))
    X=P.copy(); h=smax/steps; mins=[]; segmin=np.inf; prev=X.copy()
    for k in range(steps):
        k1=vel(X);k2=vel(X+0.5*h*k1);k3=vel(X+0.5*h*k2);k4=vel(X+h*k3); X=X+h/6*(k1+2*k2+2*k3+k4)
        if (k+1)%(steps//16)==0: segmin=min(segmin,seg_min(prev,X,T).min()); prev=X.copy()
    Aout=abs(sarea(X[-nt:])); Ah=abs(sarea(X[hole])); A0out=abs(sarea(P[-nt:])); A0h=abs(sarea(P[hole]))
    ar=tri_areas(X,T); ar0=tri_areas(P,T)
    rr=np.linalg.norm(X[hole],axis=1)
    return dict(hole_ratio=Ah/A0h,net_ratio=(Aout-Ah)/(A0out-A0h),minTriRatio=float((ar/ar0).min()),maxTriRatio=float((ar/ar0).max()),
                pathMinTri=float(segmin),holeRadiusSpreadRel=float(rr.std()/rr.mean()),aR=(rr.mean()/a0))
smax=np.log(RHO_A); kappa=-np.log(RHO_H)/smax
out={'smax':smax,'kappa':kappa}
cases={'q0=0.1 (R=1)':(1.0,np.sqrt(0.1)),'treble-eq':(153.341,14.990),'donut-eq':(158.148,40.480)}
for nm,(R0,a0) in cases.items():
    out[nm]={'analytic':analytic(R0,a0,smax,kappa),'discrete':discrete(R0,a0,smax,kappa)}
    out[nm]['stress_s3_analytic']=analytic(R0,a0,3.0,kappa)
    out[nm]['stress_s3_discrete']=discrete(R0,a0,3.0,kappa,steps=480)
# for q0=0.1 also Poisson reference closure
q0=0.1; S=-q0*np.log(q0)/(1-q0)-np.log(1-q0); out['poisson_q0.1_close_s']=S; out['poisson_q0.1_net_at_close']=np.exp(S)
print(json.dumps(out,indent=1,default=float))
json.dump(out,open('annulus.json','w'),indent=1,default=float)
