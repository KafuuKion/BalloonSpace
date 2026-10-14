"""Synthetic outline-only diagnostic, never seed-generation evidence."""
import json, math, pathlib, sys
import numpy as np
ROOT = pathlib.Path(__file__).resolve().parents[5]
sys.path.insert(0, str(ROOT))
from scripts.ssf_standard import ssf_generator_rn3 as g
from scripts.ssf_standard.recipe import CANONICAL_PARAMS

base = json.loads((ROOT/'data/investigations/svg-import-preview-2026-10-01/standard-seed-integration-root-v1/execution-v4/seeds/rectangleSingleRegion.seed.json').read_text())
ref = json.loads((ROOT/'data/investigations/svg-import-preview-2026-10-01/static-reference-port-v1/frozen/references/round-v3/round.balloonmesh').read_text())
# Actual frozen standard data, corresponding to production profile coordinates.
P = np.array([[p['x'], p['y']] for p in ref['keyframes']['standard']])
ids = list(range(144,166))+list(range(0,22))
profile = P[ids]
origin = (P[144]+P[21])/2
profile -= origin

def outline(W, H, segments=60, slope=0.0, power=None, shoulder=None):
    # ccw: body right join -> top right -> top left -> left join -> left neck -> right neck.
    # u along outward axis = -y. The source body is a genuine rectangle, with exact retained area sizing.
    bodyH = 0.07296587699003967/(2*W)
    body = [[W,0],[W,bodyH],[-W,bodyH],[-W,0]]
    lp, rp = profile[:22].copy(), profile[22:].copy()
    lp[:,1] -= H; rp[:,1] -= H
    def curve(top, join, sign, endSlope):
        dy=join[1]-top[1]; dw=sign*(join[0]-top[0]); m=endSlope*dy
        out=[]
        for i in range(1,segments):
            t=i/segments
            b=3*t*t-2*t*t*t if power is None else t**power
            w=sign*top[0]+dw*b+m*(t*t*t-t*t)
            out.append([sign*w,top[1]+dy*t])
        return out
    def waist(top, sign):
        if shoulder is None:
            return curve(top,[sign*W,0],sign,slope)
        halfwidth,height=shoulder
        mid=[sign*halfwidth,-H+height]
        return curve(top,mid,sign,0)+[mid]+curve(mid,[sign*W,0],sign,slope)
    lw=waist(lp[0],-1);rw=waist(rp[-1],1)
    points=np.array(body + lw[::-1] + lp.tolist() + rp.tolist() + rw)
    # Frozen left list is top->lip; right is lip->top.
    leftroot=4+len(lw)+19
    rightroot=4+len(lw)+22+2
    nozzle=list(range(leftroot,rightroot+1))
    lip=[leftroot+2,leftroot+3]; knot=[leftroot+1,leftroot+4]
    raw={'vertexCount':len(points),'keyframes':{'standard':[dict(x=float(x),y=float(y)) for x,y in points]},'loops':[dict(kind='outer',start=0,count=len(points))], 'interior':{'meanValueWeights':[],'triangles':[]},'throats':[dict(isNozzle=True,vertexIDs=nozzle)], 'chambers':[dict(lambdaStd=g.LSTD)],'nozzle':{'vertices':nozzle,'lips':lip,'knot':knot,'axis':dict(x=0,y=-1)},'lambdaMax':g.LMAX}
    return raw

def diagnose(W,H,segments=60,slope=0,power=None,shoulder=None):
    raw=outline(W,H,segments,slope,power,shoulder)
    nm=g.NormalInput(raw,'synthetic-diagnostic-only')
    capture=[]
    original=g.arc_band_curve
    def curve(thB,m,XJ,XB,L,r0,SB,n=6001):
        z=np.linspace(0,1,n); th=thB*g.S(z**m)
        integral=float(np.trapezoid(np.sin(th),z)); sig=(XB-XJ)/integral if integral else float('inf')
        capture.append(dict(thetaB_deg=math.degrees(thB),XJ=XJ,XB=XB,L=L,Sigma=sig,lower=SB*L,upper=r0*L,J=(sig/L-SB)/(r0-SB)))
        return original(thB,m,XJ,XB,L,r0,SB,n)
    g.arc_band_curve=curve
    try:
        c=g.CylNeckMap(nm,dict(CANONICAL_PARAMS))
        return dict(W=W,H=H,segments=segments,slope=slope,power=power,accepted=True,uB=c.u_B,uJ=c.uJ,rampTop=c.ramp_lo,bands=capture)
    except Exception as e:
        return dict(W=W,H=H,segments=segments,slope=slope,power=power,accepted=False,error=str(e),bands=capture)
    finally:
        g.arc_band_curve=original

if __name__=='__main__':
    results=[]
    for W in [.05,.052,.055,.06,.07,.08,.1,.12,.15,.2,.27]:
        for H in [.02,.04,.06,.08,.1,.12,.15,.18,.2,.25,.3,.4,.5,.7,1.0]:
            results.append(diagnose(W,H))
    output=ROOT/'data/investigations/svg-import-preview-2026-10-01/attachment-compatibility-preparation-v1/synthetic-outline-diagnostic.json'
    output.write_text(json.dumps({'scope':'synthetic outline geometry only; no real SVG export or SSF asset evidence','rows':results},indent=2))
    print(json.dumps([r for r in results if r['accepted']],indent=2))
