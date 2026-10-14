#!/usr/bin/env python3
"""One serial move of six exact fully conserved historical GitAI batches."""
import datetime,hashlib,json,os,subprocess,sys
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches'
SCRIPT=OUT/'move_preserved_batches.py'
PIN='550a22a933fb33cd8df7d8a1d77b0b4c35749bbab2aff13eedd1204e74772522'
PINS=['e2b273652ff0c5cfd80a365eb36a5db03a2c1bbfe39f61c4914270b13f0c86a1','18906b6dfdc29f78d8a530d946d10c3e0373db9a3c7efcd19047321c2887c816','ba42d6825c961dda35c9c67989dd72e40f4b1c6f94b1cd55541cbb18b81afb4b','bcd4e1de2dbadb4e8f46032df8496f143c1425aa10aad06965921f61fcc992ce','71622bd94a49061966f61e064222ed7fea5021d9aa0cb0bd2552fbcab43f0c31','1c87251dbb1f6bab538b1d8666e4f64b7b20070704b3e5406047c4bdebe4dfc9']
JOURNAL=OUT/'move-stages.jsonl'
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
if JOURNAL.exists():raise SystemExit('Existing journal: reconcile, never automatically repeat')
if sha(SCRIPT)!=PIN:raise SystemExit('Reviewed mover changed')
for n,pin in enumerate(PINS,1):
 if sha(OUT/f'historical-remainder-{n:03d}-move-admission.json')!=pin:raise SystemExit('Exact admission changed')
with JOURNAL.open('x') as j:
 for n,pin in enumerate(PINS,1):
  batch=f'historical-remainder-{n:03d}'
  def event(state,**kw):
   r={'state':state,'batch_id':batch,'utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),**kw};j.write(json.dumps(r)+'\n');j.flush();os.fsync(j.fileno());print(json.dumps(r),flush=True)
  if sha(SCRIPT)!=PIN:raise SystemExit('Mover changed between batches')
  event('intent',mover_sha256=PIN,admission_sha256=pin)
  r=subprocess.run([sys.executable,str(SCRIPT),'--admission',str(OUT/(batch+'-move-admission.json')),'--admission-sha256',pin,'--owner-admitted','--manual-historical-rehydrate-gate'],cwd=ROOT)
  event('completed' if r.returncode==0 else 'stopped',exit=r.returncode)
  if r.returncode:raise SystemExit(r.returncode)
