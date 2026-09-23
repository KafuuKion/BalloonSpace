import sys,numpy as np
sys.path.insert(0,'/var/folders/61/xkzbh2bd0v7_m0vjv_cr0q940000gr/T/tri-state-A')
from srcflow import load
def affs(X0,X1,T):
    a,b,c=X0[T[:,0]],X0[T[:,1]],X0[T[:,2]]; E0=np.stack([b-a,c-a],-1)
    a1,b1,c1=X1[T[:,0]],X1[T[:,1]],X1[T[:,2]]; E1=np.stack([b1-a1,c1-a1],-1)
    return E1@np.linalg.inv(E0)
def symmin(A):
    S=0.5*(A+np.swapaxes(A,1,2)); return np.linalg.eigvalsh(S)[:,0]
def detmin_chord(A):
    # det((1-t)I+tA) quadratic in t, min over [0,1]
    tr=A[:,0,0]+A[:,1,1]; de=np.linalg.det(A)
    # det = (1-t)^2 + t(1-t)tr + t^2 de
    ts=np.linspace(0,1,2001)[:,None]
    v=(1-ts)**2+ts*(1-ts)*tr+ts**2*de
    return v.min(0)
for sh in ['round','treble','notes','bunny','donut','heart','rabbit-cookie']:
    I=load(sh); nb=I['nb']; T=I['tris']; Wm=I['Wm']
    P=np.load(f'path_{sh}.npz')['path']
    D,N,M=P[0][:nb],P[16][:nb],P[-1][:nb]
    mv=lambda B: np.vstack([B,Wm@B])
    out=[]
    for lab,X0,X1 in (('DN',mv(N),mv(D)),('NM',mv(N),mv(M)),('NMadv',P[16],P[-1]),('NDadv',P[16],P[0])):
        A=affs(X0,X1,T); s=symmin(A); dm=detmin_chord(A)
        out.append(f"{lab}: symmin={s.min():.4f} nfail={(s<=0).sum()} chordDetMin={dm.min():.4f}")
    print(sh,' | '.join(out))
