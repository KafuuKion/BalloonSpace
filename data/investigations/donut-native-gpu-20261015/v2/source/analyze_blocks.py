from pathlib import Path
import json,time,struct,copy
import fixture_lib as pc
from prepare_block import build,R
census={x['frame']:x for x in json.loads((pc.PAYLOAD/'CURRENT-FIXTURE-CENSUS.json').read_text())};records=[];out=R/'build/active-primitive-block'
for frame in [1560,1561,489,495,508]:
 a,g,f,proofs,fields=pc.validate(frame,census[frame])
 for pi in range(len(proofs)):
  primitive=next(i for i,o in enumerate(g['drawOwners']) if o.get('patch')==pi);m=build(frame,primitive,out);records.append(m)
  # Pins and index domains are checked on generated bounded blocks, no GPU launch.
  for name,pin in m['files'].items():
   b=(out/name).read_bytes();assert len(b)==pin['bytes'] and pc.sha(b)==pin['sha256']
  words=list(struct.unpack('<'+str((out/'exactRows.bin').stat().st_size//4)+'I',(out/'exactRows.bin').read_bytes()))
  def validate_row(w):
   assert w[16]<=7 and w[17:]==[0,0,0] and any(w[12:16])
   for term in range(3):assert any(w[4*term:4*term+4]) or not (w[16]&(1<<term))
  for i in range(0,len(words),20):validate_row(words[i:i+20])
  row=words[:20];row[:4]=[0]*4;row[16]|=1
  try:validate_row(row)
  except AssertionError:pass
  else:raise AssertionError('negative-zero accepted')
  print(frame,pi,m['rows'],m['activeInputBytesIncludingUniform'],flush=True)
(R/'prepared/bounded-block-analysis.json').write_text(json.dumps({'version':'current-chart-fixture-metal-barycentric/2','GPUExecuted':False,'blocks':records,'maximumActiveFixtureInputBytes':max(x['activeInputBytesIncludingUniform'] for x in records),'scalarSubstitutionChecks':sum(x['exactSubstitutionScalarChecks'] for x in records),'negativeZeroRowRejectedPerBlock':True,'fullExpansionMaterialized':False,'scope':'Only one scratch block reused; recipe/pins preserved per tested block; numerical phase remains stopped.'},indent=2)+'\n')
