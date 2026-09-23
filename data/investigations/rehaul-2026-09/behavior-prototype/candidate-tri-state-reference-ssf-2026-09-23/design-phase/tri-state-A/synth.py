import numpy as np, json
from srcflow import hole_velocity, sarea, RHO_A, RHO_H
from check import tri_areas, seg_min, boundary_check
smax=np.log(RHO_A); kappa=-np.log(RHO_H)/smax
def mesh(inner, outer, nt=96, nr=14):
    th=np.linspace(0,2*np.pi,nt,endpoint=False); P=[]
    for i in range(nr+1):
        rho=i/nr
        for t in th: P.append((1-rho)*inner(t)+rho*outer(t))
    P=np.array(P); T=[]
    for i in range(nr):
        for j in range(nt):
            a=i*nt+j; b=i*nt+(j+1)%nt; c=(i+1)*nt+j; d=(i+1)*nt+(j+1)%nt; T+=[[a,b,d],[a,d,c]]
    T=np.array(T); ar=tri_areas(P,T); T[ar<0]=T[ar<0][:,[0,2,1]]; return P,T,nt,nr
def run(P,T,nt,nr,smax,steps=240):
    hole=np.arange(nt); c=np.zeros(2)
    def vel(X): return 0.5*(X-c)+hole_velocity(X,X[hole],-(1+kappa))
    X=P.copy(); h=smax/steps; prev=X.copy(); segmin=np.inf; frames=[]
    for k in range(steps):
        k1=vel(X);k2=vel(X+0.5*h*k1);k3=vel(X+0.5*h*k2);k4=vel(X+h*k3); X=X+h/6*(k1+2*k2+2*k3+k4)
        if (k+1)%(steps//16)==0: segmin=min(segmin,seg_min(prev,X,T).min()); prev=X.copy()
    loops=[{'start':nr*nt,'count':nt,'kind':'outer'},{'start':0,'count':nt,'kind':'hole'}]
    def st(Y):
        H=Y[:nt]; O=Y[nr*nt:]; Ah=abs(sarea(H)); Ao=abs(sarea(O)); cr,g=boundary_check(Y,loops)
        C=H-H.mean(0); ev=np.sqrt(np.linalg.eigvalsh(np.cov(C.T)))
        # wall thickness: min distance hole ring to outer ring
        wall=np.min(np.linalg.norm(H[:,None,:]-O[None,:,:],axis=-1))
        return Ah,Ao-Ah,ev,cr,g,wall
    A0=st(P); A1=st(X); ar=tri_areas(X,T)/tri_areas(P,T)
    return dict(hole_ratio=A1[0]/A0[0],net_ratio=A1[1]/A0[1],pca_minor_ratio=A1[2][0]/A0[2][0],pca_major_ratio=A1[2][1]/A0[2][1],
                aspect_N=A0[2][1]/A0[2][0],aspect_M=A1[2][1]/A1[2][0],crossings=A1[3],gap5_ratio=A1[4]/A0[4],wall_ratio=A1[5]/A0[5],
                triRatio_min=float(ar.min()),triRatio_max=float(ar.max()),pathSegMinPositive=bool(segmin>0))
out={}
circ=lambda r,c=(0,0): (lambda t: np.array([c[0]+r*np.cos(t),c[1]+r*np.sin(t)]))
ell=lambda a,b: (lambda t: np.array([a*np.cos(t),b*np.sin(t)]))
out['ellipse_hole_aspect2.5']=run(*mesh(ell(0.25,0.1),circ(1.0)),smax)
out['ellipse_hole_aspect5']=run(*mesh(ell(0.35,0.07),circ(1.0)),smax)
out['offcentre_hole_wall0.05R']=run(*mesh(circ(0.25,(0.70,0)),circ(1.0)),smax)
out['thin_ring_q0.81']=run(*mesh(circ(0.9),circ(1.0),nr=6),smax)
print(json.dumps(out,indent=0,default=float))
json.dump(out,open('synth.json','w'),indent=1,default=float)
