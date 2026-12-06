import json, sys, math
sys.path.insert(0, sys.argv[1])
from bsol import selfx
R='~/Documents/Dev/BalloonSpace/data/worktrees/emptynotch/Resources/NC7/assets/'
def mindist_nonadj(p, lo, hi, gap=6):
    # min distance between vertex i in [lo,hi] and any non-neighbour segment
    best=(9,None)
    n=len(p)
    for i in range(lo,hi+1):
        for j in range(n):
            if min((i-j)%n,(j-i)%n) < gap: continue
            a=p[j]; b=p[(j+1)%n]; q=p[i]
            dx,dy=b[0]-a[0],b[1]-a[1]; L=dx*dx+dy*dy
            t=max(0,min(1,((q[0]-a[0])*dx+(q[1]-a[1])*dy)/L)) if L>0 else 0
            d=math.hypot(q[0]-a[0]-t*dx,q[1]-a[1]-t*dy)
            if d<best[0]: best=(d,(i,j))
    return best
for fam in ['bunny','notes','treble','heart','rabbit-cookie','round']:
    try: m=json.load(open(R+fam+'.nc7geometry.json'))['geometry_payload']
    except Exception as e: print(fam,'missing'); continue
    kf=m['keyframes']; n0=m['loops'][0]['count']
    for k in ['deflated','standard']:
        p=[(q['x'],q['y']) if isinstance(q,dict) else tuple(q[:2]) for q in kf[k]][:n0]
        xs=selfx(p)
        md=mindist_nonadj(p,0,n0-1)
        print(fam,k,n0,'selfx',xs[:4],len(xs),'min nonadj dist %.3f mm at'%(md[0]*1000),md[1])
