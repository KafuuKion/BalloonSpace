import numpy as np, sys, json
from solver import Author
from mvc import mvc
from common import tri_area, chord_min
def ring_mesh(R,a,nt=96,nh=96):
    # outer CCW 0..nt-1, hole CW nt..nt+nh-1, interior rings
    th=np.arange(nt)*2*np.pi/nt
    outer=np.c_[R*np.cos(th),R*np.sin(th)]
    hole=np.c_[a*np.cos(-th),a*np.sin(-th)]
    B=np.vstack([outer,hole]); nb=2*nt
    h=2*np.pi*np.sqrt(R*a)/nt
    nr=max(2,int(round(np.log(R/a)/(2*np.pi/nt))))  # geometric spacing ~ square cells
    rs=a*(R/a)**(np.arange(1,nr)/nr)
    inter=np.vstack([np.c_[r*np.cos(th+(i%2)*np.pi/nt),r*np.sin(th+(i%2)*np.pi/nt)] for i,r in enumerate(rs)])
    X=np.vstack([B,inter])
    # connectivity: ring index map
    ringidx=[np.arange(nt,2*nt)[::-1]]  # hole ordered by +theta: hole vertex j is at -th[j]; reversed -> ascending angle
    # hole vertex nt+j at angle -th[j] = th[(nt-j)%nt]; build map angle index->vertex
    hmap=np.array([nt+((nt-i)%nt) for i in range(nt)])
    rings=[hmap]+[nb+i*nt+np.arange(nt) for i in range(len(rs))]+[np.arange(nt)]
    # offsets: hole ring angle offset 0, interior ring i offset (i%2)*half, outer 0
    offs=[0]+[(i%2) for i in range(len(rs))]+[0]
    T=[]
    for k in range(len(rings)-1):
        A=rings[k];Bq=rings[k+1]
        for j in range(nt):
            j1=(j+1)%nt
            a0,a1,b0,b1=A[j],A[j1],Bq[j],Bq[j1]
            if offs[k+1]>=offs[k]: T+= [[a0,a1,b0],[a1,b1,b0]] if offs[k+1]==offs[k] else [[a0,a1,b0],[a1,b1,b0]]
            else: T+=[[a0,a1,b1],[a0,b1,b0]]
    T=np.array(T)
    ar=tri_area(X,T); T[ar<0]=T[ar<0][:,[0,2,1]]
    return X,T,nb,nt
def run(R,a,rnet,rho,label,steps=20,whole=1e3):
    X,T,nb,nt=ring_mesh(R,a)
    W=mvc(X[nb:],X[:nb],[(0,nt),(nt,nt)])
    S=np.vstack([np.eye(nb),W])
    XN=S@X[:nb]
    au=Author(XN,T,S,nb,[],None)
    A_out=np.pi*R*R; A_h=np.pi*a*a; An=A_out-A_h
    oidx=np.arange(nt); hidx=np.arange(nt,2*nt)
    b=X[:nb].copy(); log=[]
    for j in range(1,steps+1):
        t=j/steps
        ell=np.full(len(T),0.5*np.log(1+t*(rnet-1)))
        terms=[([oidx,hidx],[1,1],An*(1+t*(rnet-1)),1e3)]
        if rho is not None: terms.append(([hidx],[-1],A_h*(1+t*(rho-1)),whole))
        bprev=b; b,E,it=au.solve(b,ell,terms)
        Xs=S@b; ta=tri_area(Xs,T)
        from solver import loop_area_grad
        ao=loop_area_grad(b,oidx)[0]; ah=-loop_area_grad(b,hidx)[0]
        cm=chord_min(S@bprev,Xs,T).min()
        log.append((t,E,it,(ao-ah)/An,ah/A_h,ta.min()/(An/len(T)),cm))
    Xf=S@b; cm=chord_min(XN,Xf,T)
    ah=-loop_area_grad(b,hidx)[0]; ao=loop_area_grad(b,oidx)[0]
    hr=np.linalg.norm(b[hidx],axis=1); orr=np.linalg.norm(b[oidx],axis=1)
    # singular values
    i0,i1,i2=T.T
    Dm=np.stack([XN[i1]-XN[i0],XN[i2]-XN[i0]],-1); Ds=np.stack([Xf[i1]-Xf[i0],Xf[i2]-Xf[i0]],-1)
    sv=np.linalg.svd(Ds@np.linalg.inv(Dm),compute_uv=False)
    res=dict(label=label,R=R,a=a,q0=a*a/(R*R-a*a),rnet_target=rnet,rho_target=rho,net_ratio=(ao-ah)/An,hole_ratio=ah/A_h,
             hole_r_mean_ratio=hr.mean()/a,hole_r_spread=float(hr.std()/hr.mean()),outer_r_ratio=orr.mean()/R,
             minTri_rel_endpoint=float(tri_area(Xf,T).min()/(An/len(T))),chord_min_rel=float(cm.min()/(An/len(T))),
             sigma_max=float(sv.max()),sigma_min=float(sv.min()),aniso_max=float((sv[:,0]/sv[:,1]).max()),ntri=len(T),
             step_min_chord_rel=float(min(l[6] for l in log)/(An/len(T))))
    print(json.dumps(res))
    return res
if __name__=="__main__":
    out=[]
    R=1.0; a=np.sqrt(0.1/1.1)
    out.append(run(R,a,1.398079777,0.8,'q0=0.1 at Poisson-closure growth'))
    out.append(run(R,a,1.7266,0.8,'q0=0.1 treble-like growth'))
    out.append(run(R,a,3.0,0.8,'q0=0.1 stress growth 3x'))
    out.append(run(R,a,1.7266,None,'q0=0.1 no hole target (control)'))
    out.append(run(R,a,1.7266,0.3,'q0=0.1 aggressive hole 0.3'))
    out.append(run(153.341,14.990,1.726782,0.8,'treble equal-area ring'))
    out.append(run(158.148,40.480,1.725917,0.8,'donut equal-area ring'))
    json.dump(out,open('ring_results.json','w'),indent=1)
