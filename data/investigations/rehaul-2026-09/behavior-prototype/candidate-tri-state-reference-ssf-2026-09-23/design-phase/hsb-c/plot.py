import sys, numpy as np, matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt
mod=sys.argv[1]; exec(open(mod).read().split("if __name__")[0])
shapes=sys.argv[2].split(','); rho=float(sys.argv[3]); tau=float(sys.argv[4])
fig,axs=plt.subplots(len(shapes),3,figsize=(15,5*len(shapes)))
for row,sh in zip(np.atleast_2d(axs),shapes):
    r=run(sh,rho,tau); n=r['_n']; T=r['_T']; loops=r['_loops']
    MatN=np.vstack([r['_P'],mvc_matrix(load(sh)[0],n)@r['_P']])
    for ax,(nm,X) in zip(row,(('D',r['_mats']['D']),('N',MatN),('M',r['_mats']['M']))):
        ta=np.array([cross2(X[b]-X[a],X[c]-X[a]) for a,b,c in T])
        ax.triplot(X[:,0],X[:,1],T,lw=0.3,color='0.6')
        bad=T[ta<=0]
        for t in bad: ax.fill(X[t,0],X[t,1],'r')
        for L in loops:
            ids=list(range(L['start'],L['start']+L['count']))+[L['start']]; ax.plot(X[ids,0],X[ids,1],'k',lw=0.8)
        ax.set_aspect('equal'); ax.set_title(f"{sh} {nm} neg={len(bad)}")
plt.savefig(sys.argv[5],dpi=70,bbox_inches='tight')
