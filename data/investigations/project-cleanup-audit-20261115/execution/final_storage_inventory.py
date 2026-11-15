#!/usr/bin/env python3
"""Metadata-only final footprint, separating active data from user-purge payloads."""
import collections
import csv
import datetime
import json
import os
from pathlib import Path
import shutil

root=Path(__file__).resolve().parents[4]
top=root/'data/investigations/project-cleanup-audit-20261115'
def scan(path,exclude_deprecated=False):
    totals={'files':0,'logical_bytes':0,'allocated_bytes':0,'directories':0,'symlinks':0,'errors':[],'by_first_component':{}}
    seen=set();stack=[path]
    while stack:
        p=stack.pop()
        try:
            with os.scandir(p) as entries:
                for x in entries:
                    q=Path(x.path)
                    if exclude_deprecated and q==root/'__deprecated':continue
                    if x.is_symlink():totals['symlinks']+=1;continue
                    if x.is_dir(follow_symlinks=False):totals['directories']+=1;stack.append(q);continue
                    if not x.is_file(follow_symlinks=False):continue
                    s=x.stat(follow_symlinks=False);key=(s.st_dev,s.st_ino)
                    if key in seen:continue
                    seen.add(key)
                    group=q.relative_to(path).parts[0]
                    g=totals['by_first_component'].setdefault(group,{'files':0,'logical_bytes':0,'allocated_bytes':0})
                    for obj in (totals,g):
                        obj['files']+=1;obj['logical_bytes']+=s.st_size;obj['allocated_bytes']+=s.st_blocks*512
        except OSError as e:totals['errors'].append({'path':str(p),'error':str(e)})
    return totals

active=scan(root,True)
deprecated=scan(root/'__deprecated')
external=[]
for r in csv.DictReader((top/'location-inventory.csv').open()):
    p=Path(r['path'])
    if p==root or root in p.parents or not p.exists():continue
    if p.is_dir():
        s=scan(p);external.append({'path':str(p),**{k:v for k,v in s.items() if k!='by_first_component'}})
    elif p.is_file():
        s=p.stat();external.append({'path':str(p),'files':1,'logical_bytes':s.st_size,'allocated_bytes':s.st_blocks*512,'errors':[]})
result={'observed_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'active_project':active,'waiting_user_purge':deprecated,'remaining_external_audited_roots':external,'free_bytes_observed':shutil.disk_usage(root).free,'free_bytes_after_readonly_audit':69655896064,'measurement':'ordinary-file allocated blocks, inode-deduplicated within each root; no APFS shared extent deduction; same-volume moves reclaim 0 B','physical_reclamation_attributed_to_moves_bytes':0,'user_purge_performed':False}
(top/'FINAL-STORAGE.json').write_text(json.dumps(result,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({'active_allocated_bytes':active['allocated_bytes'],'deprecated_allocated_bytes':deprecated['allocated_bytes'],'active_files':active['files'],'external_allocated_bytes':sum(r['allocated_bytes'] for r in external),'free_bytes':result['free_bytes_observed'],'errors':len(active['errors'])+len(deprecated['errors'])+sum(len(r['errors']) for r in external)}))
