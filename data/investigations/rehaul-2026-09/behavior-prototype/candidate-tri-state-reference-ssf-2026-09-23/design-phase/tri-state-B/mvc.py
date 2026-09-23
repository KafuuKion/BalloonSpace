import numpy as np
from common import cross2
def mvc(points,B,loop_ranges):
    """B boundary positions, loop_ranges list of (start,count) with domain on the left of every loop"""
    W=np.zeros((len(points),len(B)))
    for k,x in enumerate(points):
        w=np.zeros(len(B))
        for s,c in loop_ranges:
            idx=np.arange(s,s+c); u=B[idx]-x; r=np.linalg.norm(u,axis=1)
            un=np.roll(u,-1,0); rn=np.roll(r,-1)
            th=cross2(u,un)/(r*rn+np.sum(u*un,1))   # tan(alpha_i/2)
            w[idx]+=(np.roll(th,1)+th)/r
        W[k]=w/w.sum()
    return W
