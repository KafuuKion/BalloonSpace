#!/usr/bin/env python3
"""Read-only stdlib audit of the frozen round-final mesh and sidecar."""
import hashlib, json, math
from pathlib import Path

ROOT = Path(__file__).resolve().parents[4]
BASE = ROOT / 'data/investigations/svg-import-preview-2026-10-01/static-reference-port-v1/frozen/references/round-final'
OUT = Path(__file__).resolve().parent / 'measurements.json'

def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def read(p): return json.loads(p.read_text())
def dist(a,b): return math.hypot(a[0]-b[0],a[1]-b[1])
mesh_path=BASE/'round.balloonmesh'; side_path=BASE/'round.ssf.json'
a=read(mesh_path); side=read(side_path)
NV=166; NROW=83
states={}
for name, pts in a['keyframes'].items():
    rows=[]
    lip=((pts[0]['x']+pts[-1]['x'])/2,(pts[0]['y']+pts[-1]['y'])/2)
    for k in range(49):
        A=pts[k]; B=pts[NV-1-k]
        mid=((A['x']+B['x'])/2,(A['y']+B['y'])/2)
        half=dist((A['x'],A['y']),(B['x'],B['y']))/2
        rows.append({'row':k,'vertex_pair':[k,NV-1-k], 'sideA_xy_m':[A['x'],A['y']], 'sideB_xy_m':[B['x'],B['y']], 'mid_xy_m':list(mid), 'pair_width_m':2*half,'pair_half_width_m':half,'midpoint_from_lips_m':[mid[0]-lip[0],mid[1]-lip[1]],'lip_midpoint_xy_m':list(lip)})
    # Reference row frame: lateral from side B to A, left normal points bodyward for this ordering.
    pA=pts[NROW-1]; pB=pts[NV-NROW]
    ux=(pA['x']-pB['x']); uy=(pA['y']-pB['y']); norm=math.hypot(ux,uy); u=[ux/norm,uy/norm]; v=[-u[1],u[0]]
    states[name]={'lip_vertices':[165,0], 'lip_midpoint_xy_m':list(lip),'rows_0_to_48':rows,'last_row_pair':[82,83], 'frame_at_row82':{'origin_xy_m':[(pA['x']+pB['x'])/2,(pA['y']+pB['y'])/2], 'u_lateral_B_to_A':u,'v_normal_left_of_u':v,'dot_v_with_lip_to_body':[v[0]*(lip[0]-((pA['x']+pB['x'])/2))+v[1]*(lip[1]-((pA['y']+pB['y'])/2))]}}
summary={'inputs':{str(mesh_path.relative_to(ROOT)):{'sha256':sha(mesh_path),'bytes':mesh_path.stat().st_size},str(side_path.relative_to(ROOT)):{'sha256':sha(side_path),'bytes':side_path.stat().st_size}},'mesh_metadata':{k:a.get(k) for k in ('schema','shape','units','vertexCount','sourceSHA256','nozzle')},'sidecar_selected':{'generator':side.get('generator'),'normalSource':side.get('normalSource'),'neckMax':side.get('neckMax'),'reported_shoulderLength_mm':side.get('candidate',{}).get('shoulderLength_mm'),'targetShoulderLength_mm':side.get('candidate',{}).get('targetShoulderLength_mm'),'nc7':side.get('nc7')},'reference_config':{'NV':NV,'NROW':NROW,'round_final':{'theta0_deg':80.0,'q':1.2,'k_e':17,'W_rule':'top','sm_pow':6.0},'row_tube_top':22,'row_band_top':48},'states':states}
OUT.write_text(json.dumps(summary,indent=2,sort_keys=True)+'\n')
print(OUT)
print(json.dumps({'input_sha256':summary['inputs'],'reported_shoulderLength_mm':side.get('candidate',{}).get('shoulderLength_mm'),'targetShoulderLength_mm':side.get('candidate',{}).get('targetShoulderLength_mm'),'state_frame':{k:v['frame_at_row82'] for k,v in states.items()}},indent=2))
