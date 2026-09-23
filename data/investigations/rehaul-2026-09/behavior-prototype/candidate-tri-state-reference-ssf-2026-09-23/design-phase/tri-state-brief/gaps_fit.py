import json, numpy as np
from measure_helpers import *
ROOT="~/Documents/Dev/BalloonSpace/Resources/meshes/"
res={}
for sh in ["round","treble","notes","bunny","donut","heart","rabbit-cookie"]:
    d=json.load(open(ROOT+sh+".balloonmesh")); loops=d['loops']
    kf={k:np.array([[p['x'],p['y']] for p in d['keyframes'][k]]) for k in ('deflated','standard','max')}
    line=[sh]
    for k in ('deflated','standard','max'):
        g,p=gap(kf[k],loops,5); line.append(f"{k}:sep>=5 gap={g*1e3:.3f}mm edges{p}")
    for k in ('deflated','max'):
        s,r=simfit(kf['standard'],kf[k]); line.append(f"{k} all-boundary sim s={s:.5f} rms={r*1e3:.3f}mm")
        if len(loops)>1:
            h=loops[1]; ids=list(range(h['start'],h['start']+h['count']))
            s,r=simfit(kf['standard'][ids],kf[k][ids]); line.append(f"{k} hole-only s={s:.5f} rms={r*1e3:.4f}mm")
    print("\n  ".join(line))
