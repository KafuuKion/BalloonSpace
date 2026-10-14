#!/usr/bin/env python3
"""Preserve the interrupted generated packet, then capture only batches 005–006."""
import ctypes, datetime, fcntl, hashlib, importlib.util, json, os, subprocess, sys
from pathlib import Path
sys.dont_write_bytecode = True
ROOT = Path('~/Documents/Dev/BalloonSpace')
ARC = ROOT/'data/archives/gitai-current-preservation-20261014'
OUT = ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches'
SCRIPT = ARC/'preserve_historical_batches.py'
PIN = '58050f871b6faa816169fc2a008dcafb03e1b82e4a06a5485df7febf260f10aa'
JOURNAL = OUT/'capture-resume-005-006.jsonl'
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
def now():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def event(j, r):
 j.write(json.dumps(r,sort_keys=True)+'\n'); j.flush(); os.fsync(j.fileno()); print(json.dumps(r),flush=True)
if sha(SCRIPT)!=PIN:raise SystemExit('Capture helper pin changed')
if JOURNAL.exists():raise SystemExit('Existing resume journal: reconcile, do not repeat')
spec=importlib.util.spec_from_file_location('capture_program',SCRIPT)
mod=importlib.util.module_from_spec(spec);spec.loader.exec_module(mod)
recipe={n:(ARC/'recovery-recipes'/n).read_bytes() for n in mod.RECIPE_SHA256}
cap,apply,_=mod.load_recipes(recipe,ARC/'recovery-recipes')
old=ARC/'historical-remainder-005'
attempts=OUT/'attempts';attempts.mkdir(exist_ok=True)
dest=attempts/'historical-remainder-005-interrupted-20261014'
if dest.exists():raise SystemExit('Interrupted attempt destination already exists')
with JOURNAL.open('x') as j:
 with (ARC/'historical-batches.capture-lease').open('r+b') as lease:
  fcntl.flock(lease.fileno(),fcntl.LOCK_EX|fcntl.LOCK_NB)
  fd=mod.open_dir(ROOT)
  try:
   paths=[old]+sorted(old.rglob('*'))
   before={str(p.relative_to(old)):{'metadata':mod.capture_entry(fd,str(p.relative_to(ROOT)),cap),'sha256':sha(p) if p.is_file() else None} for p in paths}
   event(j,{'state':'interrupted-attempt-rename-intent','utc':now(),'source':str(old),'destination':str(dest),'entries':before,'source_gitai_payloads_untouched':True})
   libc=ctypes.CDLL(None,use_errno=True);fn=libc.renameatx_np
   fn.argtypes=[ctypes.c_int,ctypes.c_char_p,ctypes.c_int,ctypes.c_char_p,ctypes.c_uint]
   sfd=mod.open_dir(old.parent);dfd=mod.open_dir(dest.parent)
   try:
    if fn(sfd,old.name.encode(),dfd,dest.name.encode(),4):raise OSError(ctypes.get_errno(),'Exclusive interrupted attempt rename failed')
    os.fsync(sfd);os.fsync(dfd)
   finally:os.close(sfd);os.close(dfd)
   after={str(p.relative_to(dest)):{'metadata':mod.capture_entry(fd,str(p.relative_to(ROOT)),cap),'sha256':sha(p) if p.is_file() else None} for p in [dest]+sorted(dest.rglob('*'))}
   if before.keys()!=after.keys():raise RuntimeError('Interrupted pathset changed')
   for k,b in before.items():
    bn=mod.source_norm(b['metadata'],apply);an=mod.source_norm(after[k]['metadata'],apply)
    if k=='.':bn.pop('ctime_ns');an.pop('ctime_ns')
    if bn!=an or b['sha256']!=after[k]['sha256']:raise RuntimeError('Interrupted generated packet conservation mismatch')
   event(j,{'state':'interrupted-attempt-preserved','utc':now(),'destination':str(dest),'entries':after,'pass':True,'top_level_native_rename_ctime_exception_only':True})
  finally:os.close(fd)
 for n in (5,6):
  if sha(SCRIPT)!=PIN:raise SystemExit('Capture helper SHA changed')
  batch=f'historical-remainder-{n:03d}';target=OUT/'restore-tests.noindex'/batch
  event(j,{'state':'intent','batch_id':batch,'utc':now(),'free_bytes':os.statvfs(ROOT).f_bavail*os.statvfs(ROOT).f_frsize})
  proc=subprocess.run([sys.executable,str(SCRIPT),'capture','--batch',batch,'--destination',str(target),'--owner-admitted'],cwd=ROOT)
  event(j,{'state':'completed' if proc.returncode==0 else 'stopped','batch_id':batch,'utc':now(),'exit':proc.returncode})
  if proc.returncode:raise SystemExit(proc.returncode)
