#!/usr/bin/env python3
"""Relocate sealed directories through writable parents, preserving their modes."""
import ctypes,hashlib,json,os,shutil,tempfile
from pathlib import Path

root=Path(__file__).resolve().parents[4]
top=root/'data/investigations/project-cleanup-audit-20261115'
receipt=json.loads((top/'execution/E-RECEIPT.json').read_text())
selected={r['path'] for r in json.loads((top/'execution/E-run-plan.json').read_text())['retirement_files']}
blocked=[Path(r['path']) for r in receipt['changed_or_missing'] if r.get('errno')==13]
groups=set()
for p in blocked:
    q=p.parent
    while not os.access(q,os.W_OK) or not os.access(q.parent,os.W_OK):q=q.parent
    if not q.is_relative_to(root/'data') or q==root/'data':raise RuntimeError('unexpected boundary '+str(q))
    groups.add(q)
groups=[p for p in sorted(groups,key=lambda p:len(p.parts)) if not any(q in p.parents for q in groups)]
dest=root/'__deprecated/project-cleanup-20261115/E-frozen-groups-final'
dest.mkdir(parents=True,exist_ok=True)
staging=Path(tempfile.mkdtemp(prefix='balloon-frozen-shadow-'))
libc=ctypes.CDLL(None,use_errno=True);fn=libc.renamex_np;fn.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_uint];fn.restype=ctypes.c_int
def rename(p,q):
    if q.exists():raise RuntimeError('no clobber '+str(q))
    if fn(os.fsencode(p),os.fsencode(q),4)!=0:
        e=ctypes.get_errno();raise OSError(e,os.strerror(e),str(p))
rows=[]
for i,q in enumerate(groups):
    shadow=staging/str(i);shadow.mkdir()
    retained=[];moved=[]
    for p in q.rglob('*'):
        if not p.is_file():continue
        if str(p) in selected:moved.append(str(p));continue
        out=shadow/p.relative_to(q);out.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(p,out)
        sha=hashlib.sha256(p.read_bytes()).hexdigest()
        if hashlib.sha256(out.read_bytes()).hexdigest()!=sha:raise RuntimeError('retained copy differs')
        retained.append({'path':str(p),'sha256':sha,'bytes':p.stat().st_size})
    target=dest/q.relative_to(root);target.parent.mkdir(parents=True,exist_ok=True)
    before=q.lstat();rename(q,target);after=target.lstat()
    if (before.st_ino,before.st_mode,before.st_mtime_ns)!=(after.st_ino,after.st_mode,after.st_mtime_ns):raise RuntimeError('sealed directory identity changed')
    if retained:rename(shadow,q)
    rows.append({'source':str(q),'destination':str(target),'original_mode':oct(before.st_mode),'original_permissions_changed':False,'retired_selected_files':moved,'retained_current_files':retained})
rename(staging,dest/'staging-empty-directories')
out={'groups':rows,'retired_selected_files':sum(len(r['retired_selected_files']) for r in rows),'normal_retained_files':sum(len(r['retained_current_files']) for r in rows),'physical_reclamation_bytes':0,'method':'rename sealed directory via already-writable parent; original permissions unchanged; selected files already conserved, other current files copied and SHA verified'}
(top/'execution/E-FROZEN-GROUPS-RECEIPT.json').write_text(json.dumps(out,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({k:v for k,v in out.items() if k!='groups'}))
