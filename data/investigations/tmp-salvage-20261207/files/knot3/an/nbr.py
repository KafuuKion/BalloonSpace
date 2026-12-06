import sys,math
sys.path.insert(0,sys.argv[1]); from bsol import read
# nbr.py <toolsdir> <bsol> <frame> <k>: cap +-k neighbours in window-relative coords (mm): (dist to nearest window face, along)
d=read(sys.argv[2]); nz=d['nozzle']; f=int(sys.argv[3]); k=int(sys.argv[4])
fr=next(x for x in d['frames'] if x['n']==f); P=fr['pts']; L=fr['loops'][0]
cs=set(c[0] for c in fr['contacts'])
print('f%d %s windows'%(f,fr['phase']),[tuple(round(v*1000,1) for v in w) for w in fr['windows']])
ra=nz[0]; rb=nz[-1]
seq=[(ra-j)%L for j in range(k,0,-1)]+nz+[(rb+j)%L for j in range(1,k+1)]
for v in seq:
    x,y=P[v][0]*1000,P[v][1]*1000
    tag='cap' if v in nz else ''
    print('%4d %-3s %s (%.2f,%.2f)'%(v,tag,'*' if v in cs else ' ',x,y))
