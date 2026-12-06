import sys,math
sys.path.insert(0,sys.argv[1]); from bsol import read
# kshape.py <toolsdir> <bsol> <frame...>: nozzle patch in root-chord frame (mm): x along rootA->rootB, y outward
d=read(sys.argv[2]); nz=d['nozzle']
print('nozzle',nz)
for fs in sys.argv[3:]:
    f=int(fs); fr=next(x for x in d['frames'] if x['n']==f); P=fr['pts']
    # nozzle order in header unknown: print raw then patch
    pts=[(P[v][0]*1000,P[v][1]*1000) for v in nz]
    a=0
    for k in range(len(pts)):
        x1,y1=pts[k];x2,y2=pts[(k+1)%len(pts)];a+=x1*y2-x2*y1
    print('f%d %s fill %.2f area(header order) %.1f'%(f,fr['phase'],fr['fill'],a/2),' '.join('%d:(%.1f,%.1f)'%(v,x,y) for v,(x,y) in zip(nz,pts)))
