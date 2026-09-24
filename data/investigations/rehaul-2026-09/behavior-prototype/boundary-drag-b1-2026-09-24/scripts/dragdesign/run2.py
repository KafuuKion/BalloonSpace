from fem import *
def grab_weights(g, vid):
    # arc-length gaussian on the loop of vid, sigma=0.3 sqrt(A/pi)
    X=g['X']; d=g['d']
    lp=[l for l in d['loops'] if l['start']<=vid<l['start']+l['count']][0]
    idx=list(range(lp['start'],lp['start']+lp['count'])); k0=idx.index(vid); n=len(idx)
    L=[np.linalg.norm(X[idx[(k+1)%n]]-X[idx[k]]) for k in range(n)]
    s=np.zeros(n)
    for k in range(1,n//2+1):
        s[(k0+k)%n]=s[(k0+k-1)%n]+L[(k0+k-1)%n]
        s[(k0-k)%n]=s[(k0-k+1)%n]+L[(k0-k)%n]
    sig=0.3*np.sqrt(g['A']/np.pi); w=np.exp(-0.5*(s/sig)**2); w[w<1e-9]=0; w/=w.sum()
    W=np.zeros(len(X)); W[idx]=w; return W
def windward_ind(g,u,vh,thr=0.5):
    nb=g['nb']; vn=vertex_normals(g); X=g['X']
    outer=[e[0] for e in g['edges'] if e[4]=='outer']
    ind=-(u*vn).sum(1)
    w=[i for i in outer if vn[i]@vh>thr]
    ext=(X[:nb]@vh).max()-(X[:nb]@vh).min()
    im=max(w,key=lambda i: ind[i])
    return ind[im], ext, im
vh=np.array([1.0,0.0])
for s in ['round','notes']:
    g=load(s); K=stiffness(g); X=g['X']; m=g['m']; M=g['M']
    top=max([e[0] for e in g['edges'] if e[4]=='outer'], key=lambda i: X[i,1])
    for v in [1.0,3.0]:
        res=[]
        for model in ['270','two','wind']:
            if model=='270':
                f=-(g['C']*m/M)[:,None]*vh[None,:]*v*v
            else:
                f,_=drag_loads(g,vh,v,model)
            # move: uniform field balance
            fb,F,tau=balance(g,f); u=solve(g,K,fb.ravel()); dm,ext,im=windward_ind(g,u,vh)
            # grab at top: anchor force = -F distributed by gaussian weights; torque balanced by d'Alembert rotation
            W=grab_weights(g,top); fg=f-W[:,None]*F[None,:]
            fgb,F2,tau2=balance(g,fg); u2=solve(g,K,fgb.ravel()); dg,_,_=windward_ind(g,u2,vh)
            res.append(f"{model}: F={-F@vh:.4f}N move={dm*1e3:.3f}mm({dm/ext*100:.3f}%) grabTop={dg*1e3:.3f}mm({dg/ext*100:.3f}%) maxU={np.abs(u2).max()*1e3:.2f}mm")
        print(f"{s} v={v} ext={ext*1e3:.0f}mm  "+" | ".join(res))
