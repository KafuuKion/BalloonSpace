import sys,re,collections
# stg.py pos.log ids(comma) frames(a-b) : per-substep per-stage mouth area and positions summary
path,ids,fr=sys.argv[1],[int(x) for x in sys.argv[2].split(',')],sys.argv[3]
fa,fb=[int(x) for x in fr.split('-')]
def area(P):
    a=0
    for k in range(len(P)):
        x1,y1=P[k];x2,y2=P[(k+1)%len(P)];a+=x1*y2-x2*y1
    return a/2
prev=None;sub=0;lastf=None
for line in open(path):
    t=line.split();f=int(t[1][1:]);st=t[2]
    if f<fa or f>fb: continue
    pos={}
    for tok in t[3:]:
        v,xy=tok.split(':');x,y=xy.split(',');pos[int(v)]=(float(x),float(y))
    if not all(i in pos for i in ids): continue
    A=area([pos[i] for i in ids])
    if st.startswith('0.5'):
        if f!=lastf: sub=0;lastf=f
        sub+=1; print()
        print('f%d s%d'%(f,sub),end=' ')
    print('%s:%.1f'%(st,A),end=' ')
print()
