import json, sys, math
R='~/Documents/Dev/BalloonSpace/data/worktrees/emptynotch/Resources/NC7/assets/'
fam=sys.argv[1]; a0,a1,b0,b1=map(int,sys.argv[2:6])
m=json.load(open(R+fam+'.nc7geometry.json'))['geometry_payload']
for k in ['deflated','standard']:
    p=[(q['x'],q['y']) for q in m['keyframes'][k]]
    best=[]
    for i in range(a0,a1+1):
        d=min((math.hypot(p[i][0]-p[j][0],p[i][1]-p[j][1]),j) for j in range(b0,b1+1))
        best.append('%d-%d:%.2f'%(i,d[1],d[0]*1000))
    print(fam,k,' '.join(best))
