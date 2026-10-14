"""Exact transport recovery/impulse/guard analysis only; no GPU dispatch."""
from pathlib import Path
from fractions import Fraction as Q
import json,struct,hashlib,time
import fixture_lib as pc
import v2_contract_reference as ref
r=Path(__file__).resolve().parents[1];p=r/'inputs/extracted/donut-native-v2-followup-packet-r1';started=time.monotonic()
evidence=json.loads((p/'BOUNDARY-CONTRACT-EVIDENCE.json').read_text());census={x['frame']:x for x in json.loads((pc.PAYLOAD/'CURRENT-FIXTURE-CENSUS.json').read_text())};frames={};basis=[];impulses=[];outside=[]
for frame in pc.FRAMES:frames[frame]=pc.validate(frame,census[frame])
for wi,w in enumerate(evidence['witnesses']):
 _,g,_,proofs,fields=frames[w['frame']];proof=proofs[w['patch']]
 for b in w['basisRecovery']:
  q=tuple(ref.from_word(x) for x in b['qFloat32Words']);corners=list(map(pc.point,proof['worldCanonical'][b['worldFace']]));C=ref.canonical(corners,q);assert C==tuple(map(Q,w['idealPointExact']));sample=pc.lookup(C,proof,fields);assert sample['source']==w['idealOriginalLookup']['source'] and sample['atlas']==w['idealOriginalLookup']['atlas']
  primitive=next(i for i,o in enumerate(g['drawOwners']) if o.get('patch')==w['patch'] and o.get('worldFace')==b['worldFace'])
  basis.append({'witness':wi,'frame':w['frame'],'patch':w['patch'],'worldFace':b['worldFace'],'primitive':primitive,'qWords':b['qFloat32Words'],'canonical':list(map(str,C)),'source':sample['source'],'atlas':sample['atlas']})
for frame,(a,g,f,proofs,fields) in frames.items():
 d=p/f'native-v1/prepared/current-v1-final/frame-{frame:04d}'
 for control in json.loads((d/'omitted-impulse-controls.json').read_text()):
  pi=control['patch'];proof=proofs[pi];ideal=tuple(map(Q,control['canonical']));wf=next(j for j,t in enumerate(proof['worldCanonical']) if min(pc.weights(ideal,list(map(pc.point,t))))>=0);corners=list(map(pc.point,proof['worldCanonical'][wf]));w=pc.weights(ideal,corners);q=tuple(pc.f32(x) for x in w[1:]);reason=None
  try:
   C=ref.canonical(corners,tuple(map(Q,q)));vertex=control['logicalVertex'];sample=pc.lookup(C,proof,[(int(i==vertex),0,0) for i in range(1418)]);assert sample['fields'][0]>0
  except ValueError as e:reason=str(e)
  primitive=next(i for i,o in enumerate(g['drawOwners']) if o.get('patch')==pi and o.get('worldFace')==wf)
  impulses.append({'frame':frame,'patch':pi,'worldFace':wf,'primitive':primitive,'logicalVertex':control['logicalVertex'],'qWords':[ref.to_word(Q(x)) for x in q],'preparationRefusal':reason,'positiveSupport':None if reason else str(sample['fields'][0]),'source':None if reason else sample['source'],'atlas':None if reason else sample['atlas']})
 for c in json.loads((d/'expected-refusals.json').read_text()):
  if c['kind']!='outside':continue
  proof=proofs[c['patch']];corners=list(map(pc.point,proof['worldCanonical'][0]));ws=pc.weights(tuple(map(Q,c['point'])),corners);q=tuple(pc.f32(x) for x in ws[1:]);reason=None
  try:ref.admit_q(*map(Q,q))
  except ValueError as e:reason=str(e)
  assert reason=='exact-simplex-outside'
  outside.append({'frame':frame,'patch':c['patch'],'worldFace':0,'canonicalOutside':c['point'],'qWords':[ref.to_word(Q(x)) for x in q],'expectedRefusal':reason})
assert len({x['witness'] for x in basis})==173 and len(basis)==285 and len(impulses)==169 and len(outside)==18
report={'schema':'native-v2-exact-host-transport-analysis/1','GPUExecuted':False,'basisWitnesses':173,'basisRepresentations':len(basis),'basis':basis,'omittedImpulses':impulses,'impulsePreparationRefusals':sum(x['preparationRefusal'] is not None for x in impulses),'outsideControls':outside,'sourceIdentity':pc.SOURCE,'seconds':time.monotonic()-started,'scope':'Exact original factorized lookup after primitive q transport; host analysis only. GPU numerical phase stopped on operation-model mismatch.'}
(r/'prepared/exact-transport-analysis.json').write_text(json.dumps(report,indent=2)+'\n');print(json.dumps({k:report[k] for k in ['basisWitnesses','basisRepresentations','impulsePreparationRefusals','seconds']}))
