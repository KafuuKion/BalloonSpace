#!/usr/bin/env python3
"""Package quiescent connected496 cold evidence in <=180 MiB helper batches."""
import collections, json, os, subprocess, sys
from pathlib import Path
BASE=Path('~/Documents/Dev/BalloonSpace')
ROOT=BASE/'data/investigations/storage-consolidation-20261014/root'
REPORT=BASE/'data/investigations/storage-consolidation-20261014/report/archive-preservation-review'
PROTECTED=BASE/'data/archives/preservation-review-20261014/connected496-cpu-profile-20261011-0143'
RECEIPT=BASE/'data/archives/preservation-review-20261014/move-receipts/protect-connected496-cpu-profile-20261011-0143-3.json'
STAGE=ROOT/'restoration/connected496-archive-input-20261014/symlink-payload'
LIMIT=180*1024**2
rows=json.loads(RECEIPT.read_text())['before']
by={r['path']:r for r in rows}
children=collections.defaultdict(list)
for p in by:
    if p!='.': children[os.path.dirname(p) or '.'].append(p)
def logical(p):
    r=by[p]
    if r['type']=='file': return r.get('bytes',0)
    if r['type']=='link': return 0
    return sum(logical(c) for c in children[p])
units=[]
def descend(p):
    r=by[p]
    if r['type']=='link':
        units.append({'path':p,'bytes':0,'kind':'link'}); return
    if r['type']!='dir':
        units.append({'path':p,'bytes':r.get('bytes',0),'kind':r['type']}); return
    n=logical(p)
    if n<=LIMIT:
        units.append({'path':p,'bytes':n,'kind':'dir'}); return
    for c in children[p]: descend(c)
for p in children['.']: descend(p)
link_rows=[r for r in rows if r['type']=='link']
nonlinks=[u for u in units if u['kind']!='link']
# Every original entry must be represented by one selected subtree or the two separately staged links.
covered=[]
for u in nonlinks:
    covered.extend(r['path'] for r in rows if r['path']==u['path'] or r['path'].startswith(u['path']+'/'))
assert len(covered)==len(set(covered)), 'overlapping archive source units'
expected={r['path'] for r in rows if r['path']!='.' and r['type']!='link'}
structural_dirs={p for p in expected if by[p]['type']=='dir' and any(u['path'].startswith(p+'/') for u in nonlinks)}
assert set(covered)|structural_dirs==expected, f'inventory coverage mismatch missing={len(expected-(set(covered)|structural_dirs))} extra={len(set(covered)-expected)}'
# Stage the only two source symlinks in one small tree so the archive helper records their target strings.
STAGE.mkdir(parents=True,exist_ok=False)
for r in link_rows:
    dst=STAGE/r['path']
    dst.parent.mkdir(parents=True,exist_ok=True)
    os.symlink(r['target'],dst)
    os.lchmod(dst,r['mode'])
    if os.lstat(dst).st_uid!=r['uid'] or os.lstat(dst).st_gid!=r['gid']:
        os.lchown(dst,r['uid'],r['gid'])
# First-fit-decreasing keeps each source logical payload below 180 MiB.
bins=[]
for u in sorted(nonlinks,key=lambda u:u['bytes'],reverse=True):
    placed=False
    for b in bins:
        if b['logical_bytes']+u['bytes']<=LIMIT:
            b['units'].append(u); b['logical_bytes']+=u['bytes']; placed=True; break
    if not placed: bins.append({'logical_bytes':u['bytes'],'units':[u]})
assert len(bins)==7, f'expected seven bounded parts, got {len(bins)}'
# Include staged source symlinks with the last data part (archive topics remain a compact set).
bins[-1]['staged_symlink_payload']=str(STAGE)
plan={'schema':1,'batch':'connected496-cpu-profile-20261011-0143','limit_bytes':LIMIT,'parts':[],'metadata_only_structural_directories':sorted(structural_dirs),'source_symlinks':[{'path':r['path'],'target':r['target'],'mode':r['mode'],'uid':r['uid'],'gid':r['gid'],'mtime_ns':r['mtime_ns']} for r in link_rows]}
helper=ROOT/'archive_verified.py'
for i,b in enumerate(bins,1):
    label=f'archive-reviewed-connected496-profile-20261014-{i:02d}'
    sources=[str(PROTECTED/u['path']) for u in b['units']]
    if b.get('staged_symlink_payload'): sources.append(b['staged_symlink_payload'])
    assert all(Path(s).exists() for s in sources)
    args=['python3',str(helper),label,*sources,'--project-relative','--preserve-known-xattrs','--min-free-gib=5.5']
    plan['parts'].append({'label':label,'logical_bytes':b['logical_bytes'],'source_unit_count':len(b['units']),'source_units':[u['path'] for u in b['units']],'staged_symlink_payload':bool(b.get('staged_symlink_payload'))})
planpath=REPORT/'connected496-archive-plan.json'
planpath.write_text(json.dumps(plan,indent=2)+'\n')
for n,part in enumerate(plan['parts'],1):
    label=part['label']; print(f'START {n}/7 {label} logical={part["logical_bytes"]} units={part["source_unit_count"]}',flush=True)
    sources=[str(PROTECTED/u['path']) for u in bins[n-1]['units']]
    if bins[n-1].get('staged_symlink_payload'): sources.append(bins[n-1]['staged_symlink_payload'])
    proc=subprocess.run(['python3',str(helper),label,*sources,'--project-relative','--preserve-known-xattrs','--min-free-gib=5.5'],cwd=BASE,text=True,capture_output=True)
    if proc.returncode:
        print('FAILED',label,'stdout=',proc.stdout[-2000:],'stderr=',proc.stderr[-4000:],flush=True)
        raise SystemExit(proc.returncode)
    topic=BASE/'data/archives'/label
    verify=json.loads((topic/'verification.json').read_text())
    assert verify['full_restore'] and verify['member_hash_verification'] and verify['xz_integrity']
    part.update({'archive':verify['archive'],'archive_sha256':verify['sha256'],'archive_bytes':verify['archive_bytes'],'member_count':verify['member_count'],'restore_root':verify['restore_root'],'extended_attribute_count':verify['extended_attribute_count']})
    planpath.write_text(json.dumps(plan,indent=2)+'\n')
    print(f'DONE {n}/7 {label} archive_bytes={verify["archive_bytes"]} members={verify["member_count"]} sha256={verify["sha256"]}',flush=True)
print('ALL_ARCHIVE_PARTS_VERIFIED',flush=True)
