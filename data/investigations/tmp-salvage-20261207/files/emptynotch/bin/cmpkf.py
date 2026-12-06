# cmpkf.py <bindir> <bsol> <family> <frame>...: compare a frame's outline with the deflated keyframe (rigid fit), per-vertex dev
import json, sys, math
sys.path.insert(0, sys.argv[1])
from bsol import read
R='~/Documents/Dev/BalloonSpace/data/worktrees/emptynotch/Resources/NC7/assets/'
ex,nz,F=read(sys.argv[2]); fam=sys.argv[3]; frs=[int(x) for x in sys.argv[4:]]
m=json.load(open(R+fam+'.nc7geometry.json'))['geometry_payload']
D=[(q['x'],q['y']) for q in m['keyframes']['deflated']]
def area(p): return 0.5*sum(p[i][0]*p[(i+1)%len(p)][1]-p[(i+1)%len(p)][0]*p[i][1] for i in range(len(p)))
def fit(a,b):
    # rigid fit of a onto b (Kabsch 2D)
    n=len(a); ca=(sum(x for x,_ in a)/n,sum(y for _,y in a)/n); cb=(sum(x for x,_ in b)/n,sum(y for _,y in b)/n)
    s=c=0
    for (ax,ay),(bx,by) in zip(a,b):
        ax-=ca[0]; ay-=ca[1]; bx-=cb[0]; by-=cb[1]
        c+=ax*bx+ay*by; s+=ax*by-ay*bx
    th=math.atan2(s,c); co,si=math.cos(th),math.sin(th)
    return [(cb[0]+co*(x-ca[0])-si*(y-ca[1]), cb[1]+si*(x-ca[0])+co*(y-ca[1])) for x,y in a]
for f in F:
    if f['n'] not in frs: continue
    p=f['pts'][:f['ls'][0]]
    q=fit(p,D)
    d=[math.hypot(q[i][0]-D[i][0],q[i][1]-D[i][1])*1000 for i in range(len(p))]
    print('f%d %s fill %.3f area %.0f mm2 (kf deflated %.0f) maxdev %.1f mm @v%d rms %.1f'%(f['n'],f['phase'],f['fill'],abs(area(p))*1e6,abs(area(D))*1e6,max(d),d.index(max(d)),math.sqrt(sum(x*x for x in d)/len(d))))
