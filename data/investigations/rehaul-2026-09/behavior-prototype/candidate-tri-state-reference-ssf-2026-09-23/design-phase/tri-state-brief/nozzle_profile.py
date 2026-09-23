import json, numpy as np
ROOT="~/Documents/Dev/BalloonSpace/Resources/meshes/"
for sh in ["round","treble","notes","bunny","donut","heart","rabbit-cookie"]:
    d=json.load(open(ROOT+sh+".balloonmesh")); n=d['loops'][0]['count']
    ax=np.array([d['nozzle']['axis']['x'],d['nozzle']['axis']['y']]); pp=np.array([-ax[1],ax[0]])
    for k in ('standard',):
        P=np.array([[p['x'],p['y']] for p in d['keyframes'][k]])
        lipmid=(P[n-1]+P[0])/2
        row=[]
        for v in [n-6,n-5,n-4,n-3,n-2,n-1,0,1,2,3,4,5]:
            r=P[v]-lipmid; row.append(f"{v}:({r@ax*1e3:+.1f},{r@pp*1e3:+.1f})")
        print(sh,k,"axis",ax.round(3)," ".join(row))
