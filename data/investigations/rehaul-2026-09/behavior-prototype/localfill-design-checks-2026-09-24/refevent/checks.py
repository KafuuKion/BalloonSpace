import sys, time, numpy as np
from alloc import *
from demo import regions, rowvals, run, point, NAMES, FGS
c=sys.argv[1]
if c=='split':
    M=Model('notes'); D=M.dist(nozzle=True)
    st=M.initial(0.0); st['xc']=0.3*(NG-1); t=time.time(); a=M.sweep(st,M.A_of_fill(0.3),D); t1=time.time()-t
    st=M.initial(0.0); t=time.time()
    for fg in np.linspace(0.02,0.3,15): st['xc']=fg*(NG-1); st=M.sweep(st,M.A_of_fill(fg),D)
    t2=time.time()-t
    print('split 1 vs 15 sweeps to fglob 0.3: max|df|=%.2e, open sets equal=%s, events %d, time %.2fs / %.2fs'%(np.abs(M.fills(a)-M.fills(st)).max(),(a['open']==st['open']).all(),a['events'],t1,t2))
if c=='cont':
    M=Model('notes'); lab=regions(M); p=point(M,'RH'); g0=M.g[:,NG//2]
    for dp in [0.0,0.002,0.005]:
        q=p+np.array([dp,0.0]); D=M.dist(q)
        st=M.initial(0.0,nozzle=False)
        for fg in [0.1,0.2,0.25,0.3]: st['xc']=fg*(NG-1); st=M.sweep(st,M.A_of_fill(fg),D)
        f=M.fills(st)
        if dp==0: f0=f
        print('cursor RH + %.3f m: regions'%dp,' '.join('%s %.3f'%(n,x) for n,x in zip(NAMES['notes'],rowvals(M,f,lab))),' area-weighted L1 vs base %.4f, max|df| %.3f'%((g0*np.abs(f-f0)).sum()/g0.sum(),np.abs(f-f0).max()))
if c=='hist':
    M=Model('notes'); lab=regions(M)
    st,_=run(M,M.dist(nozzle=True),True,[0.1,0.2,0.25],'history: nozzle to 0.25 ...')
    st,_=run(M,M.dist(point(M,'RH')),False,[0.3,0.35,0.4,0.45,0.5],'... then cursor at RH from the committed state',st=st)
if c=='deflate':
    M=Model('notes'); lab=regions(M)
    st=M.initial(0.5,allopen=True,nozzle=True); st['A']=M.A_of_fill(0.5)
    run(M,M.dist(nozzle=True),True,[0.45,0.4,0.35,0.3,0.25,0.2,0.15,0.1,0.05],'deflate from standard through nozzle vent',st=st)
    st=M.initial(0.5,allopen=True,nozzle=False); st['A']=M.A_of_fill(0.5)
    run(M,M.dist(point(M,'RH')),False,[0.45,0.4,0.35,0.3,0.25,0.2,0.15,0.1,0.05],'deflate from standard, cursor vent at RH',st=st)
if c=='bunnyfull':
    M=Model('bunny'); run(M,M.dist(point(M,'LE')),False,FGS,'cursor LE',show=(0.1,0.2))
if c in ('notes-nozzle','notes-cursor'):
    M=Model('notes')
    if c=='notes-nozzle': run(M,M.dist(nozzle=True),True,FGS,'nozzle',show=(0.2,0.3))
    else: run(M,M.dist(point(M,'RH')),False,FGS,'cursor RH')
