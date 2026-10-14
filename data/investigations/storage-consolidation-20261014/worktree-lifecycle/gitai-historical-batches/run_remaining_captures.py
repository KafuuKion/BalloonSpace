#!/usr/bin/env python3
import datetime,hashlib,json,os,subprocess,sys
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
SCRIPT=ROOT/'data/archives/gitai-current-preservation-20261014/preserve_historical_batches.py'
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches'
PIN='58050f871b6faa816169fc2a008dcafb03e1b82e4a06a5485df7febf260f10aa'
JOURNAL=OUT/'capture-stages.jsonl'
if JOURNAL.exists():raise SystemExit('Existing runner journal, inspect before retry')
with JOURNAL.open('x') as j:
 for n in range(2,7):
  if hashlib.sha256(SCRIPT.read_bytes()).hexdigest()!=PIN:raise SystemExit('Capture script SHA changed; stop source remains intact')
  batch=f'historical-remainder-{n:03d}';dest=OUT/'restore-tests.noindex'/batch
  r={'state':'intent','batch_id':batch,'utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'free_bytes':os.statvfs(ROOT).f_bavail*os.statvfs(ROOT).f_frsize};j.write(json.dumps(r)+'\n');j.flush();os.fsync(j.fileno());print(json.dumps(r),flush=True)
  proc=subprocess.run([sys.executable,str(SCRIPT),'capture','--batch',batch,'--destination',str(dest),'--owner-admitted'],cwd=ROOT)
  r={'state':'completed' if proc.returncode==0 else 'stopped','batch_id':batch,'utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'exit':proc.returncode};j.write(json.dumps(r)+'\n');j.flush();os.fsync(j.fileno());print(json.dumps(r),flush=True)
  if proc.returncode:raise SystemExit(proc.returncode)
