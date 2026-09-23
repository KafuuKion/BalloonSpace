import numpy as np, matplotlib; matplotlib.use('Agg'); import matplotlib.pyplot as plt, json
from srcflow import load
fig,axs=plt.subplots(2,3,figsize=(15,10))
for k,sh in enumerate(["treble","notes","bunny"]):
    z=np.load(f'path_{sh}.npz'); P=z['path']; I=load(sh); nb=I['nb']
    ax=axs[0,k]
    for idx,col in ((0,'b'),(16,'k'),(32,'r')):
        X=P[idx]
        for L in I['loops']:
            Q=X[L['start']:L['start']+L['count']]; Q=np.vstack([Q,Q[:1]]); ax.plot(Q[:,0]*1e3,Q[:,1]*1e3,col,lw=0.8)
    Lg=I['kf']['max']
    for L in I['loops']:
        Q=Lg[L['start']:L['start']+L['count']]; Q=np.vstack([Q,Q[:1]]); ax.plot(Q[:,0]*1e3,Q[:,1]*1e3,'g--',lw=0.5)
    ax.set_aspect('equal'); ax.set_title(sh+' D(b) N(k) M(r) legacyM(g--)')
    ax=axs[1,k]; X=P[0]
    ax.triplot(X[:,0]*1e3,X[:,1]*1e3,z['T'],lw=0.3); ax.set_aspect('equal'); ax.set_title(sh+' deflated mesh')
plt.savefig('overview.png',dpi=110)
fig,ax=plt.subplots(1,2,figsize=(12,6)); I=load('treble'); P=np.load('path_treble.npz')['path']; L=I['loops'][1]
for idx,col in ((16,'k'),(24,'m'),(32,'r')):
    Q=P[idx][L['start']:L['start']+L['count']]; Q=Q-Q.mean(0); Q=np.vstack([Q,Q[:1]]); ax[0].plot(Q[:,0]*1e3,Q[:,1]*1e3,col)
ax[0].set_aspect('equal'); ax[0].set_title('treble hole N/mid/M centred')
X=P[32]; ax[1].triplot(X[:,0]*1e3,X[:,1]*1e3,np.load('path_treble.npz')['T'],lw=0.3); ax[1].set_aspect('equal')
c=P[32][L['start']:L['start']+L['count']].mean(0)*1e3; ax[1].set_xlim(c[0]-60,c[0]+60); ax[1].set_ylim(c[1]-60,c[1]+60)
plt.savefig('treble_hole.png',dpi=110)
