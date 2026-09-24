import json, math
R='~/Documents/Dev/BalloonSpace/Resources/meshes/'
def load(name):
    d=json.load(open(R+name+'.balloonmesh'))
    I=d['interior']; K=d['keyframes']
    nb=d['vertexCount']
    kf={}
    for k in ['deflated','standard','max']:
        B=[(p['x'],p['y']) for p in K[k]]
        P=list(B)
        for mv in I['meanValueWeights']:
            idx=mv['indices']; w=mv['weights']
            x=sum(w[i]*B[j][0] for i,j in enumerate(idx)); y=sum(w[i]*B[j][1] for i,j in enumerate(idx))
            P.append((x,y))
        kf[k]=P
    return d,kf
if __name__=='__main__':
    import sys
    for n in ['notes','bunny']:
        d,kf=load(n)
        mv=d['interior']['meanValueWeights'][0]; print(n, list(mv.keys()), len(kf['standard']), len(d['interior']['triangles']))
        P=kf['standard']; xs=[p[0] for p in P]; ys=[p[1] for p in P]
        x0,x1,y0,y1=min(xs),max(xs),min(ys),max(ys); print(' bbox',x0,x1,y0,y1)
        W,H=60,28; g=[[' ']*W for _ in range(H)]
        for i,p in enumerate(P[:d['vertexCount']]):
            c=int((p[0]-x0)/(x1-x0)*(W-1)); r=int((y1-p[1])/(y1-y0)*(H-1)); g[r][c]='#' if i%8 else str((i//8)%10)
        print('\n'.join(''.join(r) for r in g))
