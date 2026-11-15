#!/usr/bin/env python3
"""Install the reviewed, independent G candidate with reversible no-clobber renames."""
import ctypes
import datetime
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
from prepare_transaction import stamp

plan=json.loads((HERE/'INSTALLATION-PLAN.json').read_text())
candidate=Path(plan['candidate'])
ready=json.loads((candidate/'READY.json').read_text())
root=Path(plan['source']); common=root/'.git'
if plan['installable'] is not True or plan['worktree_count']!=1:raise SystemExit('not installable')
if stamp(root,common)!=ready['source_stamp']:raise SystemExit('source refs, HEAD or index changed')
env=dict(os.environ,GIT_NO_REPLACE_OBJECTS='1',GIT_OPTIONAL_LOCKS='0')
if subprocess.check_output(['git','-C',str(root),'diff','--cached','--name-only'],env=env):raise SystemExit('stage changed')
if hashlib.sha256((candidate/'candidate-index').read_bytes()).hexdigest()!=ready['candidate_index_sha256']:raise SystemExit('candidate index changed')
retired=Path(plan['retirement'])
if retired.exists():raise SystemExit('retirement destination exists')
retired.mkdir(parents=True)
(retired/'original-git').mkdir()
log=HERE/'INSTALLATION-JOURNAL.jsonl'
libc=ctypes.CDLL(None,use_errno=True)
fn=libc.renamex_np;fn.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_uint];fn.restype=ctypes.c_int
done=[]
def journal(r):
    with log.open('a') as f:
        f.write(json.dumps({'at':datetime.datetime.now(datetime.timezone.utc).isoformat(),**r})+'\n');f.flush();os.fsync(f.fileno())
def move(src,dst,phase):
    src=Path(src);dst=Path(dst)
    if os.path.lexists(dst):raise RuntimeError('destination exists '+str(dst))
    before=src.lstat();meta=(before.st_dev,before.st_ino,before.st_mode,before.st_size,before.st_mtime_ns)
    journal({'action':'rename_intent','phase':phase,'source':str(src),'destination':str(dst),'metadata':meta})
    if fn(os.fsencode(src),os.fsencode(dst),4)!=0:
        err=ctypes.get_errno();raise OSError(err,os.strerror(err),str(src))
    done.append((src,dst))
    after=dst.lstat()
    if meta!=(after.st_dev,after.st_ino,after.st_mode,after.st_size,after.st_mtime_ns):raise RuntimeError('rename metadata changed')
    journal({'action':'rename_complete','phase':phase,'source':str(src),'destination':str(dst),'metadata':meta})
try:
    for r in plan['retire_moves']:move(r['source'],r['destination'],'retire-old')
    for r in plan['install_moves']:move(r['source'],r['destination'],'install-new')
    head=subprocess.check_output(['git','-C',str(root),'rev-parse','HEAD'],env=env).decode().strip()
    maps=json.loads((candidate/'commit-map.json').read_text())
    old=ready['source_stamp']['head']
    expected=maps[old]
    if head!=expected:raise RuntimeError('installed HEAD mismatch')
    if subprocess.check_output(['git','-C',str(root),'diff','--cached','--name-only'],env=env):raise RuntimeError('installed stage differs')
    if len(subprocess.check_output(['git','-C',str(root),'worktree','list','--porcelain'],env=env).split(b'worktree '))-1!=1:raise RuntimeError('worktree count differs')
    result={'status':'INSTALLED','old_head':old,'new_head':head,'old_material':str(retired),'checkout_mutations':0,'old_payload_purged':False,'physical_reclamation_bytes':0,'proof':'candidate READY checks plus inode/metadata identity for every installed component','at':datetime.datetime.now(datetime.timezone.utc).isoformat()}
    (HERE/'INSTALLATION-RECEIPT.json').write_text(json.dumps(result,indent=2)+'\n')
    journal({'action':'complete',**result})
    print(json.dumps(result))
except BaseException as e:
    journal({'action':'rollback_begin','error':str(e)})
    for src,dst in reversed(done):move(dst,src,'rollback')
    journal({'action':'rollback_complete'})
    raise
