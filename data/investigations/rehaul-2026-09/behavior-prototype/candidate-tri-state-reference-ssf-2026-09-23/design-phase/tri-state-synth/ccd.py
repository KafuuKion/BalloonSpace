import sys,numpy as np
sys.path.insert(0,'/var/folders/61/xkzbh2bd0v7_m0vjv_cr0q940000gr/T/tri-state-A')
from srcflow import load
def edges(loops):
    E=[]
    for L in loops:
        s,c=L['start'],L['count']
        for i in range(c): E.append((s+i,s+(i+1)%c))
    return np.array(E)
def ccd(P0,P1,E):
    V=np.arange(len(P0)); hits=[]; dmin=np.inf
    d=P1-P0
    for (a,b) in E:
        m=(V!=a)&(V!=b); p0=P0[m];pd=d[m]
        q0,qd=P0[a],d[a]; r0,rd=P0[b],d[b]
        e0=r0-q0; ed=rd-qd; w0=p0-q0; wd=pd-qd
        # f(t)=cross(e0+t ed, w0+t wd)
        c0=e0[0]*w0[:,1]-e0[1]*w0[:,0]
        c1=e0[0]*wd[:,1]-e0[1]*wd[:,0]+ed[0]*w0[:,1]-ed[1]*w0[:,0]
        c2=ed[0]*wd[:,1]-ed[1]*wd[:,0]
        for k in range(len(p0)):
            rts=np.roots([c2[k],c1[k],c0[k]]) if abs(c2[k])>1e-30 else (np.array([-c0[k]/c1[k]]) if abs(c1[k])>1e-30 else np.array([]))
            for t in rts:
                if abs(t.imag)>1e-12 or not (0<=t.real<=1): continue
                t=t.real; e=e0+t*ed; w=w0[k]+t*wd[k]; u=(e@w)/(e@e)
                if 0<=u<=1: hits.append((t,int(np.nonzero(m)[0][k]),a,b))
    return hits
for sh in ['round','treble','notes','bunny','donut','heart','rabbit-cookie']:
    I=load(sh); nb=I['nb']; P=np.load(f'/var/folders/61/xkzbh2bd0v7_m0vjv_cr0q940000gr/T/tri-state-A/path_{sh}.npz')['path']
    D,N,M=P[0][:nb],P[16][:nb],P[-1][:nb]; E=edges(I['loops'])
    print(sh,'DN contacts',len(ccd(N,D,E)),'NM contacts',len(ccd(N,M,E)))
