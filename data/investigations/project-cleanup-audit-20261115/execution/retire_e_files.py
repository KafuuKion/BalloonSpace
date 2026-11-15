#!/usr/bin/env python3
"""Retire the exact approved E selection, conserving file identities by rename."""
import ctypes
import json
import os
from pathlib import Path
import time

root=Path('~/Documents/Dev/BalloonSpace')
top=root/'data/investigations/project-cleanup-audit-20261115'
plan=json.loads((top/'execution/E-retirement-plan.json').read_text())
g=json.loads((top/'PRESERVATION-GATES.json').read_text())
if g.get('source_1517_verified') is not True or g.get('historical_experiments_preserved') is not True:raise SystemExit('preservation incomplete')
dest=root/'__deprecated/project-cleanup-20261115/E'
dest.mkdir(parents=True,exist_ok=True)
allowed=[root/'data'/x for x in ('investigations','exports','archives','test-data','tmp','build-evidence','tests','source-candidates')]
libc=ctypes.CDLL(None,use_errno=True)
fn=libc.renamex_np;fn.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_uint];fn.restype=ctypes.c_int
counts={'moved_files':0,'logical_bytes':0,'allocated_bytes_sum':0,'changed_or_missing':[],'physical_reclamation_bytes':0,'purge_owner':'user'}
log=top/'execution/E-moves.jsonl'
completed={}
if log.exists():
 for line in log.open():
  r=json.loads(line)
  if r['action']=='rename_complete':completed[r['source']]=r
for r in completed.values():
 st=Path(r['destination']).lstat()
 if (st.st_ino,st.st_size,st.st_mtime_ns)!=(r['inode'],r['size'],r['mtime_ns']):raise RuntimeError('prior move identity changed')
 counts['moved_files']+=1;counts['logical_bytes']+=st.st_size;counts['allocated_bytes_sum']+=st.st_blocks*512
(top/'execution/E-run-plan.json').write_text(json.dumps(plan,ensure_ascii=False)+'\n')
with log.open('a') as journal:
    for r in plan['retirement_files']:
        p=Path(r['path'])
        if not any(q in p.parents for q in allowed) or top in p.parents or 'solution-a' in p.parts:raise RuntimeError('out of scope '+str(p))
        d=dest/p.relative_to(root)
        if str(p) in completed:continue
        if d.exists():raise RuntimeError('destination exists '+str(d))
        try:s=p.lstat()
        except FileNotFoundError:
            counts['changed_or_missing'].append({'path':str(p),'reason':'missing'});continue
        if (s.st_dev,s.st_ino,s.st_size,s.st_mtime_ns)!=(r['device'],r['inode'],r['logical_bytes'],r['mtime_ns']):
            counts['changed_or_missing'].append({'path':str(p),'reason':'metadata changed; original retained'});continue
        d.parent.mkdir(parents=True,exist_ok=True)
        item={'source':str(p),'destination':str(d),'device':s.st_dev,'inode':s.st_ino,'size':s.st_size,'mode':s.st_mode,'mtime_ns':s.st_mtime_ns,'reason':r['reason']}
        journal.write(json.dumps({'action':'rename_intent',**item},ensure_ascii=False)+'\n')
        if fn(os.fsencode(p),os.fsencode(d),4)!=0:
            e=ctypes.get_errno()
            if e in (1,13,30):
                counts['changed_or_missing'].append({'path':str(p),'reason':'read-only parent; permissions unchanged','errno':e});continue
            raise OSError(e,os.strerror(e),str(p))
        after=d.lstat()
        if (s.st_dev,s.st_ino,s.st_size,s.st_mode,s.st_mtime_ns)!=(after.st_dev,after.st_ino,after.st_size,after.st_mode,after.st_mtime_ns):raise RuntimeError('moved identity differs '+str(d))
        journal.write(json.dumps({'action':'rename_complete',**item},ensure_ascii=False)+'\n')
        counts['moved_files']+=1;counts['logical_bytes']+=s.st_size;counts['allocated_bytes_sum']+=s.st_blocks*512
        if counts['moved_files']%100==0:
            journal.flush();os.fsync(journal.fileno())
            (top/'execution/E-progress.json').write_text(json.dumps(counts,ensure_ascii=False,indent=2)+'\n')
    journal.flush();os.fsync(journal.fileno())
counts['completed_utc']=time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime())
(top/'execution/E-RECEIPT.json').write_text(json.dumps(counts,ensure_ascii=False,indent=2)+'\n')
print(json.dumps(counts,ensure_ascii=False))
