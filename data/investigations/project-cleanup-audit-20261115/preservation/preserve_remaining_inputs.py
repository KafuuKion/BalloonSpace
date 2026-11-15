#!/usr/bin/env python3
"""Conserve ambiguous small configs and experiment geometry before retirement."""
import hashlib
import json
import os
from pathlib import Path
import sys

base=Path(__file__).resolve().parents[1]
run=base/'preservation/runs'/sys.argv[1]
out=base/'preservation/remaining-inputs'
out.mkdir(parents=True,exist_ok=True)
pool=out/'pool'
pool.mkdir(exist_ok=True)
selected={}
for line in (run/'unknown-configs.jsonl').open():
    r=json.loads(line); selected[r['path']]=r
keep={'.svg','.balloonmesh','.npz','.npy','.swiftfrag','.orig','.settings','.bytes','.toml','.yaml','.yml','.plist','.ini','.cfg'}
for line in (run/'unknown-objects.jsonl').open():
    r=json.loads(line);p=Path(r['path'])
    if p.suffix.lower() in keep or p.name in {'.gitignore','Makefile','Package.resolved'}:
        selected[r['path']]=r
for line in (run/'changed-since-scan.jsonl').open():
    r=json.loads(line);p=Path(r['path'])
    if p.name!='.DS_Store':selected[r['path']]=r
counts={'selected_paths':len(selected),'copied_objects':0,'copied_bytes':0,'errors':[],'large_ambiguous_configs':[]}
with (out/'members.jsonl').open('w') as f:
    for name,r in selected.items():
        p=Path(name)
        try:
            st=p.stat()
            if st.st_size>64*1024*1024:
                counts['large_ambiguous_configs'].append({'path':name,'size':st.st_size});continue
            data=p.read_bytes();sha=hashlib.sha256(data).hexdigest();dest=pool/sha
            if not dest.exists():
                with dest.open('xb') as b:b.write(data)
                counts['copied_objects']+=1;counts['copied_bytes']+=len(data)
            f.write(json.dumps({'source_path':name,'sha256':sha,'size':len(data),'pool_path':str(dest),'purpose':'exact ambiguous configuration or geometry input; no failure verdict inferred','original_metadata':{'mode':st.st_mode,'mtime_ns':st.st_mtime_ns,'device':st.st_dev,'inode':st.st_ino}},ensure_ascii=False)+'\n')
        except Exception as e:counts['errors'].append({'path':name,'error':str(e)})
for p in pool.iterdir():
    if hashlib.sha256(p.read_bytes()).hexdigest()!=p.name:raise RuntimeError('body readback mismatch '+str(p))
counts['body_readback_verified']=True
(out/'verification.json').write_text(json.dumps(counts,ensure_ascii=False,indent=2)+'\n')
print(json.dumps(counts,ensure_ascii=False))
