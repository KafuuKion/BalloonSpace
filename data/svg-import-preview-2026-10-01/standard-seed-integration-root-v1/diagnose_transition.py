from pathlib import Path
import copy,json,sys,traceback
ROOT=Path(__file__).resolve().parents[3];sys.path.insert(0,str(ROOT))
from scripts.ssf_standard import ssf_generator_rn3 as k
from scripts.ssf_standard.recipe import CANONICAL_PARAMS
HERE=Path(__file__).resolve().parent
s=json.loads((HERE/'execution-v4/seeds/rectangleSingleRegion.seed.json').read_bytes());rows=[]
# Diagnostic rectangle has fixed IDs verified from its actual seed. This is not a
# generated artifact or production policy; positive values must be rebuilt in Swift.
assert s['vertexCount']==70 and s['nozzle']['vertices']==list(range(31,37))
for h in [0.02,0.05,0.1,0.15,0.2,0.25,0.3,0.4,0.5,0.7,1.0]:
 r=copy.deepcopy(s);d=h-0.02
 for i in range(12,56):r['standard'][i]['y']-=d
 for i in range(1,12):r['standard'][i]['y']-=d*i/12
 for i in range(56,67):r['standard'][i]['y']-=d*(67-i)/12
 r.update(keyframes={'standard':r['standard']},unstretchedEdgeLength=r['compiledRestEdgeLength'],lambdaMax=r['material']['lambdaMax'])
 try:
  m=k.CylNeckMap(k.NormalInput(r,'diagnostic_only'),dict(CANONICAL_PARAMS));row={'heightMeters':h,'neckMappingAccepted':True,'uJ':m.uJ,'rampTop':m.ramp_lo,'bandArcLengths':[q['L'] for q in m.band]}
 except Exception as e:row={'heightMeters':h,'neckMappingAccepted':False,'errorType':type(e).__name__,'error':str(e)}
 rows.append(row)
(HERE/'transition-diagnostic.json').write_text(json.dumps({'scope':'synthetic coordinate diagnostic from actual rectangle seed; no asset generation, certification, or production policy','rows':rows},indent=2)+'\n');print(json.dumps(rows))
