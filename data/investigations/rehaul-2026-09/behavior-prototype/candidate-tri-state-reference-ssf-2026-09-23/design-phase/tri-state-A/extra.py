import numpy as np, json, sys
from srcflow import *; from check import *
import subprocess
out={}
for sh in sys.argv[1:]:
    I=load(sh); d=I['d']; z=np.load(f'path_{sh}.npz'); P=z['path']; nb=I['nb']
    D,N,M=P[0][:nb],P[16][:nb],P[-1][:nb]
    regs=[(c['name'],'chamber',c['vertexIDs']) for c in d['chambers']]+[(t['name'],'throat',t['vertexIDs']) for t in d['throats']]
    worst={}
    for nm,kind,ids in regs:
        vals=[]
        for s in np.linspace(-1,1,65):
            X=(1+s)*N-s*D if s<=0 else (1-s)*N+s*M   # s<=0: D..N ; s>0: N..M
            if s<=0: X=N+ s*(N-D)   # s=-1 -> D
            vals.append(abs(sarea(X[ids])))
        v=np.array(vals); drop=np.max(np.maximum.accumulate(v)-v)/v.max() if len(v) else 0
        worst[nm]=(kind,float(drop),float(v[0]/v[32]),float(v[-1]/v[32]))
    out[sh]=worst
print(json.dumps(out,indent=0))
