#!/usr/bin/env python3
"""Action-time guarded deletion of root-reviewed exact disposable paths only.

Request and complete plan live outside the disposable boundary. This never
follows links, deletes a parent batch not in the plan, or deletes elsewhere.
"""
import argparse, datetime, hashlib, json, os, stat, subprocess
from pathlib import Path
from migrate import manifest, digest

BASE=Path('~/Documents/Dev/BalloonSpace')
REPORT=BASE/'data/investigations/storage-consolidation-20261014'
BOUNDARY=BASE/'__deprecated'
AUTH=REPORT/'root/user-release-space-approval-20261014.json'

def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def free():
 s=os.statvfs(BASE);return s.f_bavail*s.f_frsize
def checked(value):
 p=Path(value)
 assert not p.is_absolute() and '..' not in p.parts and p.parts[0]=='__deprecated' and len(p.parts)>1
 path=BASE
 for part in p.parts:
  path/=part
  assert not path.is_symlink() or path==BASE/p,'Symlink parent forbidden'
 assert path.parent.resolve().is_relative_to(BOUNDARY)
 return path
def no_handles(path):
 cmd=['/usr/sbin/lsof','-t','+D',str(path)] if path.is_dir() and not path.is_symlink() else ['/usr/sbin/lsof','-t','--',str(path)]
 r=subprocess.run(cmd,capture_output=True,text=True)
 assert r.returncode in (0,1) and not r.stdout.strip(),'Handles or lsof failure: '+str(path)
def identity(path):
 s=path.lstat();return dict(dev=s.st_dev,inode=s.st_ino,uid=s.st_uid,gid=s.st_gid,mode=stat.S_IMODE(s.st_mode),mtime_ns=s.st_mtime_ns,flags=s.st_flags,type=stat.S_IFMT(s.st_mode),size=s.st_size)

proof_cache={}
def proof_json(name):
 if name not in proof_cache:proof_cache[name]=json.loads((BASE/name).read_text())
 return proof_cache[name]
def verify_reviewed_leaves(target, path, rows):
 for leaf in target.get('reviewed_leaf_targets',[]):
  leafpath=checked(leaf['path']);assert leafpath.is_relative_to(path)
  prefix=str(leafpath.relative_to(path));prefix='' if prefix=='.' else prefix
  sub=[]
  for row in rows:
   if not prefix:key=row['path']
   elif row['path']==prefix:key='.'
   elif row['path'].startswith(prefix+'/'):key=row['path'][len(prefix)+1:]
   else:continue
   sub.append(dict(row,path=key))
  # The conservation utility records depth-first order. Equality is over the
  # complete unique path map, so sibling punctuation/order cannot hide or invent
  # a mismatch after a larger parent namespace is reviewed.
  submap={r['path']:r for r in sub};assert len(submap)==len(sub)
  if leaf.get('move_receipt'):
   assert digest(BASE/leaf['move_receipt'])==leaf['move_receipt_sha256']
   moved=proof_json(leaf['move_receipt']);expected={r['path']:r for r in moved['after']}
   assert len(expected)==len(moved['after']) and moved['state']=='verified' and submap==expected,'Collapsed move snapshot differs: '+leaf['path']
  if leaf.get('source_manifest'):
   expected=next(i['manifest'] for i in proof_json(leaf['source_manifest'])['items'] if i['source']==leaf['manifest_source'])
   wanted={r['path']:r for r in expected};assert len(wanted)==len(expected) and submap==wanted,'Collapsed source differs from conserved original: '+leaf['path']
  if leaf.get('restoration_source_manifest'):
   actual={r['path']:r for r in sub};strip=leaf.get('restoration_member_prefix','').rstrip('/')
   for item in proof_json(leaf['restoration_source_manifest'])['items']:
    for row in item['manifest']:
     key=item['member_root']+('/'+row['path'] if row['path']!='.' else '')
     if strip:
      assert key.startswith(strip+'/');key=key[len(strip)+1:]
     got=actual[key]
     for field in ('type','mode','uid','gid','target','bytes','sha256'):
      if field in row:assert got.get(field)==row[field],'Collapsed restoration member differs'

p=argparse.ArgumentParser();p.add_argument('request');p.add_argument('--execute',action='store_true');p.add_argument('--plan-sha256');args=p.parse_args()
reqpath=Path(args.request).resolve();assert reqpath.is_relative_to(REPORT) and not reqpath.is_symlink()
request=json.loads(reqpath.read_text());assert request['schema']==1 and request['root_review_complete'] is True
assert request['authorization_sha256']==digest(AUTH)
paths=[checked(t['path']) for t in request['targets']]
assert all(not a.is_relative_to(b) for a in paths for b in paths if a!=b),'Overlapping targets forbidden'
assert len(set(paths))==len(paths) and paths
for proof in request['retained_proofs']:
 f=BASE/proof['path'];assert f.is_file() and not f.is_symlink() and f.resolve().is_relative_to(BASE) and not f.resolve().is_relative_to(BOUNDARY)
 assert digest(f)==proof['sha256'],'Retained proof changed: '+proof['path']
for path in paths:no_handles(path)
current=[]
for target,path in zip(request['targets'],paths):
 rows=manifest(path)
 verify_reviewed_leaves(target,path,rows)
 if target.get('move_receipt'):
  f=BASE/target['move_receipt'];assert digest(f)==target['move_receipt_sha256'];receipt=json.loads(f.read_text());moved=Path(receipt['new']);moved=str(moved.relative_to(BASE)) if moved.is_absolute() else str(moved);assert receipt['state']=='verified' and moved==target['path']
  assert rows==receipt['after'],'Moved snapshot changed'
 if target.get('source_manifest'):
  proof=json.loads((BASE/target['source_manifest']).read_text())
  expected=next(x['manifest'] for x in proof['items'] if x['source']==target['manifest_source'])
  assert rows==expected,'Current source differs from conserved archive manifest'
 if target.get('restoration_source_manifest'):
  proof=json.loads((BASE/target['restoration_source_manifest']).read_text());expected={}
  prefix=target.get('restoration_member_prefix','').rstrip('/')
  for item in proof['items']:
   for r in item['manifest']:
    key=item['member_root']+('/'+r['path'] if r['path']!='.' else '')
    if prefix:
     assert key.startswith(prefix+'/'),'Conserved member outside exact reviewed restore prefix'
     key=key[len(prefix)+1:]
    expected[key]=r
  actual={r['path']:r for r in rows}
  for key,r in expected.items():
   got=actual[key]
   for field in ('type','mode','uid','gid','target','bytes','sha256'):
    if field in r:assert got.get(field)==r[field],'Restored member differs: '+key
  for key,r in actual.items():
   if key in expected or key=='.':continue
   if r['type']=='dir':assert any(x.startswith(key+'/') for x in expected),'Unexpected restore directory'
   else:assert key=='__CONSOLIDATION_XATTRS__.json','Unexpected restore member'
 current.append(dict(path=target['path'],manifest=rows,identities=[dict(path=r['path'],**identity(path if r['path']=='.' else path/r['path'])) for r in rows]))
planpath=reqpath.with_suffix('.plan.json')
if not args.execute:
 plan=dict(schema=1,created_utc=utc(),request_sha256=digest(reqpath),authorization_sha256=digest(AUTH),targets=current,
           logical_bytes=sum(r.get('bytes',0) for t in current for r in t['manifest']),before_free_bytes=free())
 planpath.write_text(json.dumps(plan,indent=2)+'\n');print(json.dumps(dict(plan=str(planpath.relative_to(BASE)),sha256=digest(planpath),targets=len(paths),logical_bytes=plan['logical_bytes'])))
else:
 assert args.plan_sha256 and digest(planpath)==args.plan_sha256
 plan=json.loads(planpath.read_text());assert digest(reqpath)==plan['request_sha256'] and digest(AUTH)==plan['authorization_sha256'] and current==plan['targets'],'Complete frozen plan changed'
 before=free();logpath=reqpath.with_suffix('.actions.jsonl');permissionpath=reqpath.with_suffix('.disposable-directory-permissions.jsonl');permission_modes={}
 with logpath.open('x') as log, permissionpath.open('x') as permissionlog:
  for target,path in zip(current,paths):
   for r in sorted(target['identities'],key=lambda r:(r['path'].count('/'),r['path'])):
    if not stat.S_ISDIR(r['type']) or r['mode'] & stat.S_IWUSR:continue
    member=path if r['path']=='.' else path/r['path']
    assert identity(member)=={k:v for k,v in r.items() if k!='path'},'Disposable directory changed before permission adjustment'
    mode=r['mode']|stat.S_IWUSR;os.chmod(member,mode);permission_modes[(target['path'],r['path'])]=mode
    permissionlog.write(json.dumps(dict(target=target['path'],member=r['path'],old_mode=r['mode'],new_mode=mode,dev=r['dev'],inode=r['inode']))+'\n');permissionlog.flush();os.fsync(permissionlog.fileno())
   for r in sorted(target['identities'],key=lambda r:(r['path'].count('/'),r['path']!='.',r['path']),reverse=True):
    member=path if r['path']=='.' else path/r['path'];now=identity(member)
    keys=('dev','inode','uid','gid','mode','flags','type') if stat.S_ISDIR(r['type']) else tuple(now)
    expected=dict(r)
    if (target['path'],r['path']) in permission_modes:expected['mode']=permission_modes[(target['path'],r['path'])]
    assert all(now[k]==expected[k] for k in keys),'Changed member during action'
    os.rmdir(member) if stat.S_ISDIR(r['type']) else os.unlink(member)
    log.write(json.dumps(dict(target=target['path'],member=r['path'],dev=r['dev'],inode=r['inode']))+'\n')
  log.flush();os.fsync(log.fileno())
 receipt=dict(schema=1,state='deleted-authorized-reviewed-exact-batch',request=str(reqpath.relative_to(BASE)),plan_sha256=args.plan_sha256,
              paths=[t['path'] for t in current],logical_bytes_removed=plan['logical_bytes'],before_free_bytes=before,after_free_bytes=free(),
              global_free_space_delta=free()-before,attribution='Concurrent activity and APFS sharing affect the global delta; removed path bytes are separate.',completed_utc=utc())
 reqpath.with_suffix('.completed.json').write_text(json.dumps(receipt,indent=2)+'\n');print(json.dumps(receipt))
