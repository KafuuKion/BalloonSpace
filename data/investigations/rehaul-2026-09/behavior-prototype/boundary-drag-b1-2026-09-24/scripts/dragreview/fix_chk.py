import sys, json, numpy as np
sys.path.insert(0,'/var/folders/61/xkzbh2bd0v7_m0vjv_cr0q940000gr/T/dragdesign')
sys.path.insert(0,'/var/folders/61/xkzbh2bd0v7_m0vjv_cr0q940000gr/T/dragreview')
from mesh import load
from chk import forces
MASS='~/Documents/Dev/BalloonSpace/.claude/worktrees/v2-drag-design-2026-09-24/data/investigations/rehaul-2026-09/behavior-prototype/world-contact-phase2-2026-09-23/mass/'
lam=1.0
for kt in [0.0,0.02]:
  print('kt',kt)
  for s in ['round','notes','donut','heart','bunny','treble','rabbit-cookie']:
    g=load(s); n=len(g['X']); j=json.load(open(MASS+f'{s}-standard-mass.json'))
    W=j['weight_mass_kg']*9.80665; M=g['M']
    Pout=sum(e[2] for e in g['edges'] if e[4]=='outer')
    beta=g['C']/(Pout*4/(3*np.pi)*((1+lam)/2+kt))
    vh=np.array([0.0,-1.0]); f=forces(g,np.tile(vh,(n,1)),beta,kt=kt); k=-f.sum(0)@vh
    res=[]
    for kk in [g['C'],k]:
        vt=np.sqrt(abs(W)/kk); v1=np.sqrt(vt**2*(1-np.exp(-2*kk*1.0/M))); res.append((vt,v1))
    # analytic identity
    ident=beta*Pout*4/(3*np.pi)*((1+lam)/2+kt)/g['C']-1
    print(f"  {s:14s} k/C={k/g['C']:.3f} vt {res[0][0]:.2f}->{res[1][0]:.2f} ({(res[1][0]/res[0][0]-1)*100:+.1f}%) v1m {res[0][1]:.3f}->{res[1][1]:.3f} ({(res[1][1]/res[0][1]-1)*100:+.1f}%) ident={ident:.1e}")
# W2 numbers
for name,CM in [('round',0.679),('notes',0.671)]:
  for v0 in [1.0,3.0]:
    v270=v0/(1+CM*v0*0.5)
    out=[f"{c}:{(v0/(1+c*CM*v0*0.5))/v270-1:+.1%}" for c in (0.68,1.28)]
    print(name,v0,f"v270={v270:.3f}",out)
