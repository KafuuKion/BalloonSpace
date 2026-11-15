#!/usr/bin/env python3
"""Activate the exact inputs that produced the approved 1.5.17 candidate."""
import datetime,hashlib,json,os,pathlib,shutil,subprocess
out=pathlib.Path(__file__).resolve().parent;root=out.parents[3]
baseline=json.loads((out/'release-1.5.17-inputs.json').read_text());source=pathlib.Path(baseline['root'])
old=json.loads((out/'pre-promotion-author-inputs.json').read_text());assert old['restore_verified']
captured={x['path']:x for x in old['records']}
loose=out/'pre-promotion-loose'
assert baseline['release_inputs_sha256']=='e9489f57b35c30e50c21d94e38fc2acedc1d162be2065a3c793188be2aa2eb5a'
for name,row in captured.items():
    p=root/name
    if not p.exists() and (loose/name).exists():p=loose/name
    if 'sha256' in row:assert hashlib.sha256(p.read_bytes()).hexdigest()==row['sha256'],name
expected={x['path']:x for x in baseline['files']}
for name,row in expected.items():assert hashlib.sha256((source/name).read_bytes()).hexdigest()==row['sha256'],name
moved=[];extras=[]
for p in list((root/'Sources').rglob('*')):
    if not p.is_file() and not p.is_symlink():continue
    name=str(p.relative_to(root))
    if name in expected:continue
    # All author extras must already be in the independently restored carrier.
    assert name in captured or p.name=='.DS_Store',name
    extras.append((p,name))
for p,name in extras:
    dest=loose/name;dest.parent.mkdir(parents=True,exist_ok=True);assert not dest.exists()
    digest=hashlib.sha256(p.read_bytes()).hexdigest() if p.is_file() else None
    p.rename(dest);moved.append({'source':name,'retained_at':str(dest.relative_to(root)),'sha256':digest})
for p in loose.rglob('*') if loose.exists() else []:
    if p.is_file() and not any(x['retained_at']==str(p.relative_to(root)) for x in moved):
        moved.append({'source':str(p.relative_to(loose)),'retained_at':str(p.relative_to(root)),'sha256':hashlib.sha256(p.read_bytes()).hexdigest()})
copied=[]
for name,row in expected.items():
    dest=root/name
    if dest.is_file() and hashlib.sha256(dest.read_bytes()).hexdigest()==row['sha256']:continue
    dest.parent.mkdir(parents=True,exist_ok=True);shutil.copy2(source/name,dest);copied.append(name)
for name,row in expected.items():assert hashlib.sha256((root/name).read_bytes()).hexdigest()==row['sha256'],name
receipt={'promoted_at':datetime.datetime.now(datetime.timezone.utc).isoformat(),'source_commit':'f175e8d15e709a3cd3a952e0e000af1b58335e35','active_root':str(root),
 'release_inputs_sha256':baseline['release_inputs_sha256'],'file_count':len(expected),'copied':copied,'old_source_extras_retained':moved,
 'prior_source_recovery':'pre-promotion-author-inputs.json','precondition_1':'active inputs match the actual 1.5.17 build fingerprint; no rebuild required'}
(out/'active-source-1.5.17.json').write_text(json.dumps(receipt,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({'matched_inputs':len(expected),'copied':len(copied),'retained_old_source_extras':len(moved),'source_commit':receipt['source_commit']}))
