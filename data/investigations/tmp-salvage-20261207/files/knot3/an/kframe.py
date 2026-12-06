import sys,math
sys.path.insert(0,sys.argv[1]); from bsol import read
# kframe.py <toolsdir> <bsol> <frame...>: nozzle patch in root-chord frame (mm), x along rootA->rootB, y outward from body
d=read(sys.argv[2]); nz=d['nozzle']
for fs in sys.argv[3:]:
    f=int(fs); fr=next(x for x in d['frames'] if x['n']==f); P=fr['pts']; L=fr['loops'][0]
    cx=sum(p[0] for p in P[:L])/L*1000; cy=sum(p[1] for p in P[:L])/L*1000
    pts=[(P[v][0]*1000,P[v][1]*1000) for v in nz]
    ra,rb=pts[0],pts[-1]; mx,my=(ra[0]+rb[0])/2,(ra[1]+rb[1])/2
    ux,uy=rb[0]-ra[0],rb[1]-ra[1]; w=math.hypot(ux,uy); ux/=w; uy/=w
    nx,ny=-uy,ux
    if (mx-cx)*nx+(my-cy)*ny<0: nx,ny=-nx,-ny
    loc=[((x-mx)*ux+(y-my)*uy,(x-mx)*nx+(y-my)*ny) for x,y in pts]
    a=0
    for k in range(6):
        x1,y1=pts[k];x2,y2=pts[(k+1)%6];a+=x1*y2-x2*y1
    wins=' '.join('W(%.1f,%.1f %.1fx%.1f)'%(w_[0]*1000,w_[1]*1000,w_[2]*1000,w_[3]*1000) for w_ in fr['windows'])
    cs=set(c[0] for c in fr['contacts'])
    print('f%d %-8s area %6.1f chord %.1f '%(f,fr['phase'],a/2,w)+' '.join('%d%s(%.1f,%.1f)'%(v,'*' if v in cs else '',x,y) for v,(x,y) in zip(nz,loc)))
