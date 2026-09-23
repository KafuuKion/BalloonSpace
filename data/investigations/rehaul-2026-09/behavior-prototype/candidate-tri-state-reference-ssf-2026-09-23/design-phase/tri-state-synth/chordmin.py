import sys,numpy as np
sys.path.insert(0,'/var/folders/61/xkzbh2bd0v7_m0vjv_cr0q940000gr/T/tri-state-A')
from srcflow import load
from check import seg_min, tri_areas
for sh in ['round','treble','notes','bunny','donut','heart','rabbit-cookie']:
    I=load(sh); nb=I['nb']; T=I['tris']; Wm=I['Wm']
    P=np.load(f'/var/folders/61/xkzbh2bd0v7_m0vjv_cr0q940000gr/T/tri-state-A/path_{sh}.npz')['path']
    mv=lambda B: np.vstack([B,Wm@B])
    D,N,M=mv(P[0][:nb]),mv(P[16][:nb]),mv(P[-1][:nb])
    dev=max(np.abs(mv(P[-1][:nb])-P[-1]).max(),np.abs(mv(P[0][:nb])-P[0]).max())*1e3
    print(sh,'MVC chord min tri mm2 DN %.3f NM %.3f'%(seg_min(D,N,T).min()*1e6,seg_min(N,M,T).min()*1e6),'MVC-vs-advected max dev mm %.2f'%dev)
