import numpy as np, json, assets, measure_gap
from common import *
out={}
for sh in ['treble','notes','bunny']:
    M=load(sh); z=np.load(sh+'_new.npz')
    r={}
    for nm,B in (('newD',z['D']),('newN',z['N']),('newM',z['M']),('legD',M['kf']['deflated']),('legM',M['kf']['max'])):
        g=measure_gap.gap(B*1000,M['loops'],5); r['gap5_'+nm]=round(g[0],3)
        t=assets.turning(B*1000,M['loops'][0]); s=np.sign(t)
        r['alt_'+nm]=round(float(np.mean(s!=np.roll(s,-1))),3)
    out[sh]=r
print(json.dumps(out))
