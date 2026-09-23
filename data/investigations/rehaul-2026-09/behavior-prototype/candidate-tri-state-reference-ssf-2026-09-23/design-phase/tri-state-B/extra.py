import numpy as np, json, assets
from common import *
out={}
# locate gaps and turning flips for treble/notes/bunny new
for sh in ['treble','notes','bunny']:
    M=load(sh); z=np.load(sh+'_new.npz'); E=edges_of(M['loops'])
    P=z['N']*1000; lipm=(P[M['lip'][0]]+P[M['lip'][1]])/2
    res={}
    for nm in ('D','M'):
        B=z[nm]*1000; best=(1e9,None)
        for i in range(len(E)):
            for j in range(i+1,len(E)):
                a,b=E[i];c,d=E[j]
                if len({a,b,c,d})<4: continue
                g=min(np.linalg.norm(B[a]-B[c]),np.linalg.norm(B[a]-B[d]),np.linalg.norm(B[b]-B[c]),np.linalg.norm(B[b]-B[d]))
                if g<best[0]: best=(g,(int(a),int(b),int(c),int(d)))
        res['closest_vertex_pair_'+nm]=best
    tn=assets.turning(P,M['loops'][0]); td=assets.turning(z['D']*1000,M['loops'][0])
    fl=[int(i) for i in np.where((np.sign(td)!=np.sign(tn))&(np.abs(tn)>0.02))[0]]
    res['flip_vertices']=fl; res['flip_dist_from_lip_mm']=[round(float(np.linalg.norm(P[i]-lipm)),1) for i in fl]
    res['flip_normal_turn_rad']=[round(float(tn[i]),3) for i in fl]; res['flip_defl_turn_rad']=[round(float(td[i]),3) for i in fl]
    out[sh]=res
print(json.dumps(out))
