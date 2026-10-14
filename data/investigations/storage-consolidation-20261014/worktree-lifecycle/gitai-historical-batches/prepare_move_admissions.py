#!/usr/bin/env python3
"""Pin six complete archive/restore/independent receipts; never touch GitAI sources."""
import hashlib,json,os
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
ARC=ROOT/'data/archives/gitai-current-preservation-20261014'
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches'
PLAN_SHA='7c7577ab8fbe0bc1867608d234602b5d6e61c821acea3de45fc429eb6fb0baf9'
def pinned(p):
 b=p.read_bytes();return {'path':str(p),'sha256':hashlib.sha256(b).hexdigest()},json.loads(b)
rows={};six={}
for n in range(1,7):
 batch=f'historical-remainder-{n:03d}';packet=ARC/batch
 files={'manifest':packet/'manifest.json','capture_proof':packet/'capture-proof.json','preservation_proof':packet/'preservation-proof.json','actual_restoration_proof':OUT/'restore-tests.noindex'/(batch+'-restoration-proof.json'),'independent_review':OUT/'independent-review'/(batch+'-restore-review.json')}
 proofs={}
 for key,path in files.items():
  pin,row=pinned(path)
  if key!='manifest' and row.get('pass') is not True:raise RuntimeError('Full completed PASS required: '+key+' '+batch)
  proofs[key]=pin
 six[batch]=proofs['preservation_proof']['sha256']
 rows[batch]={'schema':'balloonspace-gitai-historical-batch-move-admission/v1','batch_id':batch,'accepted_plan_sha256':PLAN_SHA,'proofs':proofs}
for batch,row in rows.items():
 row['all_six_preservation_proof_sha256']=six
 p=OUT/(batch+'-move-admission.json')
 with p.open('x') as f:
  json.dump(row,f,indent=2);f.write('\n');f.flush();os.fsync(f.fileno())
 os.chmod(p,0o400)
 print(json.dumps({'batch_id':batch,'path':str(p),'sha256':hashlib.sha256(p.read_bytes()).hexdigest()}))
