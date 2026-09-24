from fem import *
from run2 import windward_ind
import numpy as np
vh=np.array([1.0,0.0])
for s in ['round','notes']:
    g=load(s); K=stiffness(g); X=g['X']; vn=vertex_normals(g); nb=g['nb']
    c=(g['m'][:,None]*X).sum(0)/g['M']
    f,_=drag_loads(g,vh,1.0,'two'); fb,F,tau=balance(g,f); u=solve(g,K,fb.ravel())
    ind=-(u*vn).sum(1)
    noz=set(g['d']['nozzle']['vertices']); thr=set(sum([t['vertexIDs'] for t in g['d']['throats']],[]))
    print(s,'centroid',c,'nozzle',sorted(noz),'throat',len(thr))
    for i in range(0,nb,4):
        print(f"  v{i:3d} x={X[i,0]*1e3:7.1f} y={X[i,1]*1e3:7.1f} n=({vn[i,0]:+.2f},{vn[i,1]:+.2f}) ind={ind[i]*1e3:+.3f}mm {'T' if i in thr else ''}")
