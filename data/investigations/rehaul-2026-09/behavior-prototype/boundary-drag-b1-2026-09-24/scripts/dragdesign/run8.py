from fem import *
from run4 import betas, edge_force
import numpy as np, json
MASS='~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-drag-design-2026-09-24/data/investigations/rehaul-2026-09/behavior-prototype/world-contact-phase2-2026-09-23/mass/'
print("== 8. falling (-y) in normal air: drag factor along -y, terminal speed and speed after 1 m drop (from rest), 270 vs edge lam=1")
for s in ['round','notes','donut','heart','bunny','treble','rabbit-cookie']:
    g=load(s); n=len(g['X']); j=json.load(open(MASS+f'{s}-standard-mass.json'))
    W=j['weight_mass_kg']*9.80665; M=g['M']
    vh=np.array([0.0,-1.0]); f,_=edge_force(g,np.tile(vh,(n,1)),betas(g,1.0),1.0); k=-f.sum(0)@vh
    out=[]
    for kk in [g['C'],k]:
        vt=np.sqrt(abs(W)/kk); v1=np.sqrt(vt**2*(1-np.exp(-2*kk*1.0/M)))
        out.append((vt,v1))
    print(f"{s:14s} Wnet={W*1e3:+.1f}mN k_edge/C={k/g['C']:.3f}  vt 270={out[0][0]:.2f} edge={out[1][0]:.2f} m/s; v(1m) 270={out[0][1]:.2f} edge={out[1][1]:.2f} m/s ({(out[1][1]/out[0][1]-1)*100:+.0f}%)")
