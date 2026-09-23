import json, numpy as np
ROOT="~/Documents/Dev/BalloonSpace/Resources/meshes/"
for sh in ["round","treble","notes","bunny","donut","heart","rabbit-cookie"]:
    d=json.load(open(ROOT+sh+".balloonmesh")); n=d['loops'][0]['count']
    ax=np.array([d['nozzle']['axis']['x'],d['nozzle']['axis']['y']]); pp=np.array([-ax[1],ax[0]])
    P=np.array([[p['x'],p['y']] for p in d['keyframes']['standard']])*1e3
    lipmid=(P[n-1]+P[0])/2
    row=[]
    for v in list(range(n-12,n))+list(range(0,12)):
        r=P[v]-lipmid; row.append(f"{v}:({r@ax:+.1f},{r@pp:+.1f})")
    print(sh,"axis",ax.round(3)); print("  "+" ".join(row))
    # body extent along axis
    r=(P[:n]-lipmid)@ax; print("  body axial range",r.min().round(1),r.max().round(1))
    for L in d['loops'][1:]:
        H=P[L['start']:L['start']+L['count']]; c=H.mean(0); ev=np.linalg.eigvalsh(np.cov((H-c).T)); print("  hole aspect(pca)",np.sqrt(ev[1]/ev[0]).round(2), "n",L['count'])
