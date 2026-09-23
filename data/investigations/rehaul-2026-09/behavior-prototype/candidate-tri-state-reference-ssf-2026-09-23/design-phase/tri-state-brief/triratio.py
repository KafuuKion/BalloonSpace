import json, numpy as np
ROOT="~/Documents/Dev/BalloonSpace/Resources/meshes/"
for sh in ["round","treble","notes","bunny","donut","heart","rabbit-cookie"]:
    d=json.load(open(ROOT+sh+".balloonmesh")); n=d['vertexCount']
    kf={k:np.array([[p['x'],p['y']] for p in d['keyframes'][k]]) for k in ('deflated','standard','max')}
    W=d['interior']['meanValueWeights']; T=np.array(d['interior']['triangles'])
    def mat(P): return np.vstack([P,np.array([sum(w*P[i] for i,w in zip(m['indices'],m['weights'])) for m in W])])
    A={}
    for k,P in kf.items():
        M=mat(P); a=M[T[:,1]]-M[T[:,0]]; b=M[T[:,2]]-M[T[:,0]]; A[k]=0.5*(a[:,0]*b[:,1]-a[:,1]*b[:,0])
    rd=A['deflated']/A['standard']; rm=A['max']/A['standard']
    nb=np.all(T<n,axis=1).sum()
    print(f"{sh}: tri d/n min={rd.min():.4f} med={np.median(rd):.4f} max={rd.max():.4f} | m/n min={rm.min():.4f} med={np.median(rm):.4f} max={rm.max():.4f} | all-boundary-vertex tris={nb}")
