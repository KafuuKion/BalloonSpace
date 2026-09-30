#!/usr/bin/env python3
"""Replay the exact rectangle SDF / sparse exterior projection before renderer smoothing.
Uses recorded real World2 geometry and contact vertex IDs. This is a counterfactual
stale snapshot, not a replay of the user's screenshot. No physics is rerun.
"""
import json, math, struct
from pathlib import Path
HERE=Path(__file__).resolve().parent; OUT=HERE/'current-release-2026-09-30'
source=OUT/'bunny-ground-angle90-036-frame40.ndjson'
rows=[json.loads(s) for s in source.read_text().splitlines()]; header=rows[0]
frames={r['frame']:r for r in rows if r.get('kind')=='frame'}
frozen=frames[1]; moved=frames[11]
f32=lambda a:struct.unpack('f',struct.pack('f',a))[0]
boundary=[[f32(x),f32(y)] for x,y in frozen['boundary']]
x,y,w,h=header['initialWindow']; rect=[x,moved['windowBottom'],w,h]
def sdf(p):
 x,y,w,h=rect; qx=abs(p[0]-(x+w/2))-w/2; qy=abs(p[1]-(y+h/2))-h/2
 return math.hypot(max(qx,0),max(qy,0)) if qx>0 or qy>0 else max(qx,qy)
projected=[p.copy() for p in boundary]; displacements=[]
for c in frozen['contactDetails']:
 if c['windowID']!=20: continue
 i=c['vertex']; d=sdf(boundary[i])
 if d<0:
  normal=c['normal']; projected[i]=[f32(boundary[i][k]+normal[k]*(-d+1e-4)) for k in range(2)]
  displacements.append({'vertex':i,'old':boundary[i],'projected':projected[i],'displacementMeters':math.dist(boundary[i],projected[i]),'neighborsRemainUnprojected':[(i-1)%len(boundary),(i+1)%len(boundary)]})
summary={'source':str(source),'counterfactual':'Freeze committed frame1 while the real window advances to frame11 (60mm); no new physics solve.','sourceContactDetails':frozen['contactDetails'],'currentRectangle':rect,'projectedVertices':displacements,'insideWindowVertexCountBefore':sum(sdf(p)<0 for p in boundary),'insideWindowVertexCountAfter':sum(sdf(p)<0 for p in projected),'physicalBoundaryChanged':False,'projectedBoundary':projected,'referenceSolvedBoundary':moved['boundary'],'referenceSolvedWindowContactCount':sum(c['windowID']==20 for c in moved['contactDetails'])}
(OUT/'render-projection-replay.json').write_text(json.dumps(summary,indent=2)+'\n')
# SVG displays unsmoothed mesh-buffer boundary, not full Metal output.
xs=[p[0] for p in boundary]; ys=[p[1] for p in boundary]; scale=740; left=min(xs)-.03; top=max(ys)+.04
parts=['<svg xmlns="http://www.w3.org/2000/svg" width="1200" height="410" viewBox="0 0 1200 410">','<rect width="1200" height="410" fill="white"/>']
for k,(title,points,color) in enumerate([('Frozen physical boundary, current window',boundary,'#526dc9'),('Sparse render projection, current window',projected,'#d35645'),('Solved frame11, current window',moved['boundary'],'#31856d')]):
 ox=20+k*400
 coords=lambda p:(ox+(p[0]-left)*scale,55+(top-p[1])*scale)
 line=coords([left,rect[1]])[1]
 parts.append(f'<text x="{ox}" y="25" font-size="15" font-family="sans-serif">{title}</text><rect x="{ox}" y="45" width="375" height="{line-45}" fill="#e0e0e0"/>')
 polygon=' '.join(f'{a:.3f},{b:.3f}' for a,b in map(coords,points))
 parts.append(f'<polygon points="{polygon}" fill="{color}" fill-opacity=".18" stroke="{color}" stroke-width="2"/>')
 if k==1:
  for item in displacements:
   a,b=coords(item['projected']); parts.append(f'<circle cx="{a}" cy="{b}" r="4" fill="#bd2211"/>')
parts.append('<text x="20" y="380" font-size="14" font-family="sans-serif">Real bunny geometry; controlled stale snapshot; before smoothing; not user screenshot replay</text></svg>')
(OUT/'render-projection-replay.svg').write_text(''.join(parts)+'\n')
print(json.dumps({k:v for k,v in summary.items() if k not in ('projectedBoundary','referenceSolvedBoundary','sourceContactDetails')},indent=2))
