#!/usr/bin/env python3
"""Finish untouched batches003–006 after independently reconciled batch002."""
import datetime,hashlib,json,os,subprocess,sys
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches'
SCRIPT=OUT/'move_preserved_batches_v2.py'
PIN='63f1a94095f6a80f2d2c20b62c363af7fef7262bcfee77c14b1981af7c9d1f0b'
PINS={3:'ba42d6825c961dda35c9c67989dd72e40f4b1c6f94b1cd55541cbb18b81afb4b',4:'bcd4e1de2dbadb4e8f46032df8496f143c1425aa10aad06965921f61fcc992ce',5:'71622bd94a49061966f61e064222ed7fea5021d9aa0cb0bd2552fbcab43f0c31',6:'1c87251dbb1f6bab538b1d8666e4f64b7b20070704b3e5406047c4bdebe4dfc9'}
JOURNAL=OUT/'move-stages-003-006.jsonl'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
if JOURNAL.exists():raise SystemExit('Existing journal: reconcile, never repeat')
if json.loads((OUT/'moves/historical-remainder-002/relocation-proof.json').read_bytes()).get('pass') is not True:raise SystemExit('Batch002 incomplete')
if sha(SCRIPT)!=PIN:raise SystemExit('Reviewed mover changed')
for n,pin in PINS.items():
 if sha(OUT/f'historical-remainder-{n:03d}-move-admission.json')!=pin:raise SystemExit('Exact admission changed')
with JOURNAL.open('x') as j:
 for n,pin in PINS.items():
  batch=f'historical-remainder-{n:03d}'
  def event(state,**kw):
   r={'state':state,'batch_id':batch,'utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),**kw};j.write(json.dumps(r)+'\n');j.flush();os.fsync(j.fileno());print(json.dumps(r),flush=True)
  if sha(SCRIPT)!=PIN:raise SystemExit('Mover changed between batches')
  event('intent',mover_sha256=PIN,admission_sha256=pin)
  r=subprocess.run([sys.executable,str(SCRIPT),'--admission',str(OUT/(batch+'-move-admission.json')),'--admission-sha256',pin,'--owner-admitted','--manual-historical-rehydrate-gate'],cwd=ROOT)
  event('completed' if r.returncode==0 else 'stopped',exit=r.returncode)
  if r.returncode:raise SystemExit(r.returncode)
