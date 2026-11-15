#!/usr/bin/env python3
"""Move approved A/B/D/F payloads to __deprecated. E uses its exact plan."""
import argparse
import csv
import ctypes
import datetime
import json
import os
from pathlib import Path

ROOT=Path('~/Documents/Dev/BalloonSpace')
TOP=ROOT/'data/investigations/project-cleanup-audit-20261115'
DEST=ROOT/'__deprecated/project-cleanup-20261115/approved-paths'
ap=argparse.ArgumentParser(description=__doc__)
ap.add_argument('--batches',default='ABDF')
ap.add_argument('--execute',action='store_true')
a=ap.parse_args()
rows=list(csv.DictReader((TOP/'review-batches.csv').open()))
paths=[]
for r in rows:
    if r['batch'] not in a.batches:continue
    if r['batch']=='B':
        keep={'BalloonSpace-1.2.2.app','BalloonSpace-1.3.0.app','BalloonSpace-SVGNextCandidate-1.5.17.app'}
        for p in (ROOT/'build').iterdir():
            if p.name not in keep:paths.append(('B',p))
    elif r['batch'] in 'ADF':paths.append((r['batch'],Path(r['path'])))
paths=sorted(set(paths),key=lambda v:(len(v[1].parts),str(v[1])))
minimal=[]
for group,p in paths:
    if any(q==p or q in p.parents for _,q in minimal):continue
    minimal.append((group,p))
if not a.execute:
    print(json.dumps([{'batch':g,'source':str(p),'exists':os.path.lexists(p)} for g,p in minimal],ensure_ascii=False,indent=2))
    raise SystemExit()
g=json.loads((TOP/'PRESERVATION-GATES.json').read_text())
if g.get('source_1517_verified') is not True or g.get('historical_experiments_preserved') is not True:raise SystemExit('preservation gate incomplete')
if 'D' in a.batches:
    journal=ROOT/'__deprecated/project-cleanup-20261115/worktree-retirement/journal.jsonl'
    if not journal.exists() or json.loads(journal.read_text().splitlines()[-1]).get('action')!='complete':raise SystemExit('worktree retirement must finish before D carriers')
DEST.mkdir(parents=True,exist_ok=True)
libc=ctypes.CDLL(None,use_errno=True)
fn=libc.renamex_np;fn.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_uint];fn.restype=ctypes.c_int
jpath=TOP/'execution/approved-path-moves.jsonl'
with jpath.open('a') as journal:
    def write(r):
        journal.write(json.dumps({'at':datetime.datetime.now(datetime.timezone.utc).isoformat(),**r},ensure_ascii=False)+'\n');journal.flush();os.fsync(journal.fileno())
    for group,p in minimal:
        if not os.path.lexists(p):
            write({'action':'already_retired_by_worktree_lifecycle_or_absent','batch':group,'source':str(p)});continue
        dest=DEST/group/str(p).lstrip('/')
        if os.path.lexists(dest):raise RuntimeError('destination exists '+str(dest))
        st=os.lstat(p)
        if st.st_dev!=ROOT.stat().st_dev:raise RuntimeError('cross-volume move rejected '+str(p))
        meta=(st.st_dev,st.st_ino,st.st_mode,st.st_size,st.st_mtime_ns)
        dest.parent.mkdir(parents=True,exist_ok=True)
        record={'batch':group,'source':str(p),'destination':str(dest),'metadata':meta,'physical_reclamation_bytes':0}
        write({'action':'rename_intent',**record})
        if fn(os.fsencode(p),os.fsencode(dest),4)!=0:
            err=ctypes.get_errno();raise OSError(err,os.strerror(err),str(p))
        st=os.lstat(dest)
        if meta!=(st.st_dev,st.st_ino,st.st_mode,st.st_size,st.st_mtime_ns):raise RuntimeError('metadata mismatch '+str(dest))
        write({'action':'rename_complete',**record})
    write({'action':'complete','batches':a.batches,'paths':len(minimal)})
print(json.dumps({'completed_batches':a.batches,'planned_paths':len(minimal)}))
