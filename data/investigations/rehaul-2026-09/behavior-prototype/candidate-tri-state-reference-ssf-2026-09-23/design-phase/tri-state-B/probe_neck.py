from common import *
for sh in ['treble','notes','bunny']:
    M=load(sh); P=M['kf']['standard']; n=M['n']
    lipm=(P[M['lip'][0]]+P[M['lip'][1]])/2; ax=-M['axis']  # axis points outward (down); into body = -axis
    lat=np.array([-ax[1],ax[0]])
    outer=P[:M['loops'][0]['count']]
    u=(outer-lipm)@ax; v=(outer-lipm)@lat
    # width profile: for each u, lateral span of outline crossing
    E=edges_of([M['loops'][0]])
    prof=[]
    for uu in np.arange(0,0.08,0.002):
        xs=[]
        for a,b in E:
            ua,ub=u[a],u[b]
            if (ua-uu)*(ub-uu)<0:
                t=(uu-ua)/(ub-ua); xs.append(v[a]+t*(v[b]-v[a]))
        xs=sorted(xs)
        # width of the crossing interval containing v=0-ish: take innermost pair around smallest |v|
        w=None
        if len(xs)>=2:
            # find pair bracketing the axis
            for i in range(len(xs)-1):
                if xs[i]<=0<=xs[i+1]: w=xs[i+1]-xs[i]
        prof.append((round(uu*1000),None if w is None else round(w*1000,1)))
    print(sh,'nozzle u(mm):',[round(u[i]*1000,1) for i in M['nozv']],'v:',[round(v[i]*1000,1) for i in M['nozv']])
    print(' profile',prof[:30])
