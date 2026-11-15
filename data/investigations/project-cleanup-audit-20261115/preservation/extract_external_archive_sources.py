#!/usr/bin/env python3
"""Apply the same member selection to the approved C/D project carriers."""
import concurrent.futures
import csv
import hashlib
import json
from pathlib import Path
import time
import extract_archive_sources as a

base = a.BASE
out = base/'preservation/external-archive-sources'
out.mkdir(parents=True, exist_ok=True)
# One SHA pool for both expanded carrier selections.
a.OUT = out
roots = [Path(r['path']) for r in csv.DictReader((base/'review-batches.csv').open()) if r['batch'] in {'C', 'D'}]
seen = set()
plans = []
for scan in base.glob('*scan.ndjson'):
    if scan.name == 'project-scan.ndjson':
        continue
    for line in scan.open():
        r = json.loads(line)
        if r.get('kind') != 'file': continue
        p = Path(r['root'])/r['path']
        if p in seen or not any(p == root or root in p.parents for root in roots): continue
        seen.add(p)
        if not p.name.lower().endswith(('.tar.xz', '.tar.gz', '.tgz', '.tar', '.zip')): continue
        relative = next((p.relative_to(root) for root in roots if p == root or root in p.parents), p)
        if set(relative.parts) & (a.SKIP | {'build', 'artifacts', 'raw'}): continue
        low = str(relative).lower()
        if any(x in low for x in ('cli-cache', 'module-cache', 'build-cache', 'gitai-', 'git-ai-', 'git-original')): continue
        r['absolute'] = str(p)
        plans.append(r)
(out/'plan.json').write_text(json.dumps({'carriers': plans}, ensure_ascii=False, indent=2)+'\n')
print(json.dumps({'planned_carriers':len(plans),'carrier_bytes':sum(r['logical_bytes'] for r in plans)}),flush=True)
with (out/'members.jsonl').open('w') as members, (out/'carriers.jsonl').open('w') as carriers:
    with concurrent.futures.ThreadPoolExecutor(max_workers=3) as ex:
        list(ex.map(lambda r:a.process(r,members,carriers),plans))
verified = 0
for p in a.POOL.glob('*/*'):
    if hashlib.sha256(p.read_bytes()).hexdigest() != p.name:
        raise RuntimeError('pool mismatch '+str(p))
    verified += 1
a.counts.update(unique_objects_verified=verified,completed_utc=time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()))
(out/'verification.json').write_text(json.dumps(a.counts,indent=2)+'\n')
print(json.dumps(a.counts),flush=True)
