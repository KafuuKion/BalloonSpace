import numpy as np, matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt
from common import *
import sys
shapes=sys.argv[1:]
fig,axs=plt.subplots(len(shapes),4,figsize=(16,4*len(shapes)))
for r,sh in enumerate(shapes):
    M=load(sh); z=np.load(sh+'_new.npz'); S=np.vstack([np.eye(M['n']),M['W']])
    for c,(nm,B) in enumerate([('new D',z['D']),('legacy D',M['kf']['deflated']),('new N / M',z['M']),('legacy M',M['kf']['max'])]):
        ax=axs[r,c]; X=S@B*1000
        ax.triplot(X[:,0],X[:,1],M['tris'],lw=0.2,color='0.6')
        for L in M['loops']:
            q=B[L['start']:L['start']+L['count']]*1000; q=np.vstack([q,q[:1]]); ax.plot(q[:,0],q[:,1],'k-',lw=0.8)
        if 'N' in nm:
            for L in M['loops']:
                q=z['N'][L['start']:L['start']+L['count']]*1000; q=np.vstack([q,q[:1]]); ax.plot(q[:,0],q[:,1],'b--',lw=0.6)
        for i in M['nozv']: ax.plot(*(B[i]*1000),'r.',ms=4)
        ax.set_aspect('equal'); ax.set_title(f'{sh} {nm}')
plt.tight_layout(); plt.savefig('states_'+'_'.join(shapes)+'.png',dpi=70)
