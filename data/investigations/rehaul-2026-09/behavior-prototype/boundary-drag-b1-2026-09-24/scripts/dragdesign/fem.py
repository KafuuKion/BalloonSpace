import numpy as np
from mesh import load, cr2
ALPHA=5e-5
def stiffness(g, mu=None, alpha=ALPHA):
    X,T=g['X'],g['T']; n=len(X)
    if mu is None: mu=20.0/np.sqrt(g['A'])
    K=np.zeros((2*n,2*n)); gA=np.zeros(2*n)
    for t in T:
        P=X[t]; D=np.array([P[1]-P[0],P[2]-P[0]]).T  # 2x2 columns
        sa=0.5*cr2(D[:,0],D[:,1]); A=abs(sa)
        Dinv=np.linalg.inv(D)
        # grad N for nodes 1,2 = rows of Dinv; node0 = -(sum)
        gN=np.zeros((3,2)); gN[1]=Dinv[0]; gN[2]=Dinv[1]; gN[0]=-gN[1]-gN[2]
        b1=np.zeros(6);b2=np.zeros(6);bv=np.zeros(6)
        for k in range(3):
            # du_a/dx_b = sum u_k,a * gN[k,b]
            b1[2*k]+=gN[k,0]; b1[2*k+1]-=gN[k,1]          # u1,1 - u2,2
            b2[2*k]+=gN[k,1]; b2[2*k+1]+=gN[k,0]          # u1,2 + u2,1
            bv[2*k]+=gN[k,0]; bv[2*k+1]+=gN[k,1]          # div u
        Ke=mu*A*(np.outer(b1,b1)+np.outer(b2,b2)+np.outer(bv,bv))
        dofs=np.array([[2*i,2*i+1] for i in t]).ravel()
        K[np.ix_(dofs,dofs)]+=Ke
        gA[dofs]+=A*bv  # d(area)/du = A div
    K+=np.outer(gA,gA)/alpha
    return K
def rigid_modes(g):
    X,m=g['X'],g['m']; n=len(X); c=(m[:,None]*X).sum(0)/m.sum(); r=X-c
    R=np.zeros((2*n,3)); R[0::2,0]=1; R[1::2,1]=1; R[0::2,2]=-r[:,1]; R[1::2,2]=r[:,0]
    return R,c
def solve(g,K,f):
    R,_=rigid_modes(g); m2=np.repeat(g['m'],2)
    # project f to zero net force/torque (should already be)
    Kp=K+1e3*np.max(np.diag(K))*R@np.linalg.solve(R.T@R,R.T)
    u=np.linalg.solve(Kp,f)
    # remove mass-weighted rigid part
    W=R.T*m2; coef=np.linalg.solve(W@R,W@u); u=u-R@coef
    return u.reshape(-1,2)
def drag_loads(g,vhat,v=1.0,model='two',holes=0.0,beta=None,lumping='trap'):
    X=g['X']; n=len(X); f=np.zeros((n,2))
    Pout=sum(e[2] for e in g['edges'] if e[4]=='outer')
    if beta is None:
        beta=3*np.pi*g['C']/(4*Pout) if model=='two' else 3*np.pi*g['C']/(2*Pout)
    for (i,j,L,nn,kind) in g['edges']:
        w=1.0 if kind=='outer' else holes
        if w==0: continue
        c=nn@vhat*v
        if model=='two': p=abs(c)*c
        else: p=max(c,0.0)**2
        fe=-w*beta*L*p*nn
        f[i]+=0.5*fe; f[j]+=0.5*fe
    return f,beta
def balance(g,f):
    m=g['m'];X=g['X'];M=m.sum(); c=(m[:,None]*X).sum(0)/M; r=X-c
    F=f.sum(0); tau=np.sum(r[:,0]*f[:,1]-r[:,1]*f[:,0]); I=np.sum(m*(r**2).sum(1))
    rp=np.stack([-r[:,1],r[:,0]],1)
    fb=-m[:,None]*F/M - m[:,None]*(tau/I)*rp
    return f+fb, F, tau
def vertex_normals(g):
    n=np.zeros((len(g['X']),2)); 
    for (i,j,L,nn,kind) in g['edges']:
        n[i]+=nn; n[j]+=nn
    l=np.linalg.norm(n,axis=1); l[l==0]=1
    return n/l[:,None]
def dent(g,u,vhat):
    nb=g['nb']; X=g['X']; vn=vertex_normals(g)
    ind=-(u[:nb]*vn[:nb]).sum(1)   # inward displacement
    wind=[i for i in range(nb) if vn[i]@vhat>0.3 and g['edges'] and True]
    # outer loop only
    outer=set(e[0] for e in g['edges'] if e[4]=='outer')
    wind=[i for i in wind if i in outer]
    front=max(outer,key=lambda i: X[i]@vhat)
    perp=np.array([-vhat[1],vhat[0]]); width=(X[:nb]@perp).max()-(X[:nb]@perp).min()
    return dict(front=ind[front], maxWind=max(ind[i] for i in wind), width=width,
                rearBulge=-min(ind[i] for i in outer if vn[i]@vhat<-0.3), umax=np.abs(u).max())
