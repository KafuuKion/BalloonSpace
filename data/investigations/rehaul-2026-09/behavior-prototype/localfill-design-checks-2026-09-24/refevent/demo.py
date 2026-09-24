import sys, time, numpy as np
from alloc import *
def regions(M):
    C=M.G['C']; x0,x1=C[:,0].min(),C[:,0].max(); y0,y1=C[:,1].min(),C[:,1].max()
    u=(C[:,0]-x0)/(x1-x0); v=(C[:,1]-y0)/(y1-y0); lab=[]
    for t in range(len(C)):
        if M.isc[t]: lab.append('NZ')
        elif M.name=='notes':
            if v[t]>0.80: lab.append('TOP')
            elif v[t]>0.56: lab.append('LS' if u[t]<0.5 else 'RS')
            else: lab.append('LH' if u[t]<0.46 else 'RH')
        else:
            lab.append(('LE' if u[t]<0.5 else 'RE') if v[t]>0.64 else 'BODY')
    return np.array(lab)
NAMES={'notes':['LH','LS','TOP','RS','RH'],'bunny':['LE','RE','BODY']}
def rowvals(M,f,lab):
    g0=M.g[:,NG//2]; return [(g0[lab==n]*f[lab==n]).sum()/g0[lab==n].sum() for n in NAMES[M.name]]
def run(M,D,nozzle,fgs,label,st=None,show=(),quiet=False):
    lab=regions(M)
    if st is None: st=M.initial(0.0,nozzle=nozzle)
    st['nozzle']=nozzle
    if not quiet: print('==',M.name,label,'| fglob | area-weighted mean local fill per region | P | open')
    out=[]
    for fg in fgs:
        st['xc']=fg*(NG-1); st=M.sweep(st,M.A_of_fill(fg),D); f=M.fills(st); r=rowvals(M,f,lab)
        if not quiet: print(' %.3f | '%fg+'  '.join('%s %.3f'%(n,x) for n,x in zip(NAMES[M.name],r))+' | P %.3f | open %d/%d'%(st['P'],st['open'].sum(),len(f)),flush=True)
        out.append((fg,r))
        if fg in show: print(ascii(M.G,np.where(M.isc,0,f)))
    return st,out
FGS=[0.02,0.04,0.06,0.08,0.1,0.13,0.16,0.2,0.25,0.3,0.35,0.4,0.45,0.5,0.6,0.7,0.8,0.9]
def point(M,region):
    lab=regions(M); C=M.G['C']; t=np.where(lab==region)[0]; g0=M.g[t,NG//2]
    return (C[t]*g0[:,None]).sum(0)/g0.sum()
if __name__=='__main__':
    which=sys.argv[1]; kw=eval('dict(%s)'%(sys.argv[2] if len(sys.argv)>2 else ''))
    M=Model('notes' if which.startswith('notes') else 'bunny',**kw)
    lab=regions(M)
    if which=='notes-nozzle': run(M,M.dist(nozzle=True),True,FGS,'nozzle',show=tuple(float(x) for x in sys.argv[3:]))
    if which=='notes-cursor': run(M,M.dist(point(M,'RH')),False,FGS,'cursor RH',show=tuple(float(x) for x in sys.argv[3:]))
    if which=='bunny-ear': run(M,M.dist(point(M,'LE')),False,FGS,'cursor LE',show=tuple(float(x) for x in sys.argv[3:]))
    if which=='bunny-nozzle': run(M,M.dist(nozzle=True),True,FGS,'nozzle')
