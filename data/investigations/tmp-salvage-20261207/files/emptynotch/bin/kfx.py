import json, sys
sys.path.insert(0, sys.argv[1])
from bsol import selfx
R='~/Documents/Dev/BalloonSpace/data/worktrees/emptynotch/Resources/meshes/'
for fam in ['bunny','notes','treble','donut','heart','rabbit-cookie','round']:
    m=json.load(open(R+fam+'.balloonmesh'))
    kf=m['keyframes']
    loops=m.get('loops')
    n0 = loops[0]['count'] if loops else len(kf['deflated'])
    def pts(a): return [(p['x'],p['y']) if isinstance(p,dict) else (p[0],p[1]) for p in a][:n0]
    for k in ['deflated','standard','max']:
        p=pts(kf[k]); xs=selfx(p)
        print(fam,k,len(p),'selfx',xs[:6],len(xs))
