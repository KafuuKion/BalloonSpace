import sys,math
# capframe.py pos.log ids(rootA..rootB) frames a-b [stage]: cap in root-chord frame (x along rootA->rootB, y away from window side? y = left normal)
path,ids,fr=sys.argv[1],[int(x) for x in sys.argv[2].split(',')],sys.argv[3]
stage=sys.argv[4] if len(sys.argv)>4 else '8终'
fa,fb=[int(x) for x in fr.split('-')]
last={}
for line in open(path):
    t=line.split();f=int(t[1][1:])
    if f<fa or f>fb or t[2]!=stage: continue
    pos={}
    for tok in t[3:]:
        v,xy=tok.split(':');x,y=xy.split(',');pos[int(v)]=(float(x),float(y))
    last[f]=pos
for f in sorted(last):
    pos=last[f]; P=[pos[i] for i in ids]
    ra,rb=P[0],P[-1]; ux,uy=rb[0]-ra[0],rb[1]-ra[1]; w=math.hypot(ux,uy); ux/=w;uy/=w; nx,ny=uy,-ux
    mx,my=(ra[0]+rb[0])/2,(ra[1]+rb[1])/2
    loc=[((x-mx)*ux+(y-my)*uy,(x-mx)*nx+(y-my)*ny) for x,y in P]
    a=sum(P[k][0]*P[(k+1)%6][1]-P[(k+1)%6][0]*P[k][1] for k in range(6))/2
    ang=math.degrees(math.atan2(uy,ux))
    print('f%d A=%5.1f chord %.1f dir %4.0f  '%(f,a,w,ang)+' '.join('(%.1f,%.1f)'%p for p in loc))
