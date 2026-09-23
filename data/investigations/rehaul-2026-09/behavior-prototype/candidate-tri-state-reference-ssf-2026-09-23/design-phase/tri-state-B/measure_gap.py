import numpy as np
def cross2(u,v): return u[0]*v[1]-u[1]*v[0]
def seg_pt(p,a,b):
    ab=b-a; t=np.clip(np.dot(p-a,ab)/max(np.dot(ab,ab),1e-30),0,1); return np.linalg.norm(p-(a+t*ab))
def seg_cross(a,b,c,d):
    d1=cross2(d-c,a-c); d2=cross2(d-c,b-c); d3=cross2(b-a,c-a); d4=cross2(b-a,d-a)
    return d1*d2<0 and d3*d4<0
def gap(P,loops,minsep):
    edges=[]
    for li,L in enumerate(loops):
        s,c=L['start'],L['count']
        for k in range(c): edges.append((li,k,c,s+k,s+(k+1)%c))
    best=(np.inf,None)
    for i in range(len(edges)):
        li,ki,ci,a,b=edges[i]
        for j in range(i+1,len(edges)):
            lj,kj,cj,c,d=edges[j]
            if li==lj:
                sep=min((ki-kj)%ci,(kj-ki)%ci)
                if sep<minsep: continue
            g=0.0 if seg_cross(P[a],P[b],P[c],P[d]) else min(seg_pt(P[a],P[c],P[d]),seg_pt(P[b],P[c],P[d]),seg_pt(P[c],P[a],P[b]),seg_pt(P[d],P[a],P[b]))
            if g<best[0]: best=(g,(a,b,c,d))
    return best
def simfit(A,B):
    # best similarity B ~ s R A + t ; returns s, rms
    ca,cb=A.mean(0),B.mean(0); a=A-ca; b=B-cb
    H=a.T@b; U,S,Vt=np.linalg.svd(H); D=np.diag([1,np.sign(np.linalg.det(Vt.T@U.T))]); R=Vt.T@D@U.T
    s=np.trace(np.diag(S)@D)/np.sum(a*a); r=b-(s*(R@a.T)).T
    return s,np.sqrt(np.mean(np.sum(r*r,1)))
