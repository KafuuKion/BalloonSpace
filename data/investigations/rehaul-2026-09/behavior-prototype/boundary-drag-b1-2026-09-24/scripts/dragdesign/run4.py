from fem import *
import numpy as np
np.set_printoptions(precision=4)
def betas(g,lam):
    Pout=sum(e[2] for e in g['edges'] if e[4]=='outer')
    avg=(1+lam)/2*4/(3*np.pi)   # direction average of phi_lambda(c)*c... along -v
    return g['C']/(avg*Pout)
def edge_force(g,V,beta,lam=1.0,holes=0.0,kt=0.0):
    # V: (n,2) velocities relative to air; trapezoid endpoint lumping
    f=np.zeros_like(V); P=0.0
    for (i,j,L,nn,kind) in g['edges']:
        w=1.0 if kind=='outer' else holes
        if w==0: continue
        t=np.array([-nn[1],nn[0]])
        for k in (i,j):
            c=V[k]@nn; ph=abs(c)*c if c>0 else lam*abs(c)*c
            ct=V[k]@t
            f[k]+=-w*beta*0.5*L*(ph*nn + kt*abs(ct)*ct*t)
            P+=w*beta*0.5*L*((abs(c)**3 if c>0 else lam*abs(c)**3)+kt*abs(ct)**3)
    return f,P
def main():
    print("== 1. total drag vs direction (|F|/C, lateral/C), lam=1 two-sided and lam=0 windward, outer only")
    for s in ['round','notes','donut','heart','bunny','treble','rabbit-cookie']:
        g=load(s); n=len(g['X'])
        out=[]
        for lam in [1.0,0.0]:
            b=betas(g,lam); r=[];lat=[]
            for th in np.linspace(0,2*np.pi,72,endpoint=False):
                vh=np.array([np.cos(th),np.sin(th)]); f,_=edge_force(g,np.tile(vh,(n,1)),b,lam)
                F=f.sum(0); r.append(-F@vh/g['C']); lat.append(abs(F@np.array([-vh[1],vh[0]]))/g['C'])
            out.append(f"lam={lam:.0f}: along/C min {min(r):.3f} max {max(r):.3f} mean {np.mean(r):.3f}, |lat|/C max {max(lat):.3f}")
        print(f"{s:14s} "+" ; ".join(out))
    print("== donut with hole edges included (chi_hole=1), normalized on outer only:")
    g=load('donut'); n=len(g['X']); b=betas(g,1.0)
    r=[]
    for th in np.linspace(0,2*np.pi,36,endpoint=False):
        vh=np.array([np.cos(th),np.sin(th)]); f,_=edge_force(g,np.tile(vh,(n,1)),b,1.0,holes=1.0); r.append(-f.sum(0)@vh/g['C'])
    print(f"  along/C with holes: {min(r):.3f}..{max(r):.3f}")
if __name__=="__main__": main()
