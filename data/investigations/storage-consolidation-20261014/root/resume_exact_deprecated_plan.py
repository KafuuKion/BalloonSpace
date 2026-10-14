#!/usr/bin/env python3
"""Resume the exact approved plan after a permission-only partial deletion.

Validates the original sealed manifest minus the successful-action journal. Any
new, changed or unexplained missing member aborts before further mutation. Only
directories already inside the disposable boundary may gain owner-write access.
"""
import argparse, datetime, hashlib, json, os, stat, subprocess
from pathlib import Path
from migrate import manifest,digest

BASE=Path('~/Documents/Dev/BalloonSpace')
REPORT=BASE/'data/investigations/storage-consolidation-20261014'
AUTH=REPORT/'root/user-release-space-approval-20261014.json'
def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def free():
 s=os.statvfs(BASE);return s.f_bavail*s.f_frsize
def ident(p):
 s=p.lstat();return dict(dev=s.st_dev,inode=s.st_ino,uid=s.st_uid,gid=s.st_gid,mode=stat.S_IMODE(s.st_mode),mtime_ns=s.st_mtime_ns,flags=s.st_flags,type=stat.S_IFMT(s.st_mode),size=s.st_size)
def safe(rel):
 p=Path(rel);assert not p.is_absolute() and '..' not in p.parts and p.parts[0]=='__deprecated' and len(p.parts)>1
 q=BASE
 for part in p.parts:
  q/=part;assert not q.is_symlink() or q==BASE/p
 assert q.parent.resolve().is_relative_to(BASE/'__deprecated');return q

p=argparse.ArgumentParser();p.add_argument('request');p.add_argument('--original-plan-sha256',required=True);p.add_argument('--execute',action='store_true');p.add_argument('--resume-plan-sha256');args=p.parse_args()
rp=Path(args.request).resolve();assert rp.is_relative_to(REPORT)
req=json.loads(rp.read_text());pp=rp.with_suffix('.plan.json');assert digest(pp)==args.original_plan_sha256
plan=json.loads(pp.read_text());assert digest(rp)==plan['request_sha256'] and digest(AUTH)==plan['authorization_sha256']==req['authorization_sha256']
for proof in req['retained_proofs']:
 f=BASE/proof['path'];assert f.is_file() and not f.is_symlink() and not f.resolve().is_relative_to(BASE/'__deprecated') and digest(f)==proof['sha256']
journal=rp.with_suffix('.actions.jsonl');done=[json.loads(s) for s in journal.read_text().splitlines()];keys={(r['target'],r['member']) for r in done};assert len(keys)==len(done)
original={(t['path'],r['path']):r for t in plan['targets'] for r in t['identities']};assert keys<=original.keys()
for r in done:
 assert (r['dev'],r['inode'])==(original[(r['target'],r['member'])]['dev'],original[(r['target'],r['member'])]['inode'])
 assert not os.path.lexists(safe(r['target'])/r['member'] if r['member']!='.' else safe(r['target'])),'Previously deleted member reappeared'
targets=[]
for t in plan['targets']:
 path=safe(t['path']);expected={r['path']:r for r in t['manifest'] if (t['path'],r['path']) not in keys}
 if not expected:
  assert not os.path.lexists(path);continue
 handles=subprocess.run(['/usr/sbin/lsof','-t','+D',str(path)] if path.is_dir() and not path.is_symlink() else ['/usr/sbin/lsof','-t','--',str(path)],capture_output=True,text=True)
 assert handles.returncode in (0,1) and not handles.stdout.strip(),'Open handle or lsof failure'
 current=manifest(path);assert {r['path'] for r in current}==expected.keys(),'Remaining pathset differs from original approved plan minus journal'
 identities=[]
 for r in current:
  old=expected[r['path']]
  for k,v in old.items():
   if r['type']=='dir' and k=='mtime_ns':continue
   assert r.get(k)==v,'Remaining conserved member changed: '+r['path']+' '+k
  identity=ident(path if r['path']=='.' else path/r['path']);old_id=original[(t['path'],r['path'])]
  fields=('dev','inode','uid','gid','mode','flags','type') if r['type']=='dir' else tuple(identity)
  assert all(identity[k]==old_id[k] for k in fields),'Remaining member identity changed'
  identities.append(dict(path=r['path'],**identity))
 targets.append(dict(path=t['path'],manifest=current,identities=identities))
resume=rp.with_suffix('.resume.plan.json')
if not args.execute:
 d=dict(schema=1,created_utc=utc(),request_sha256=digest(rp),original_plan_sha256=digest(pp),previous_action_journal_sha256=digest(journal),authorization_sha256=digest(AUTH),targets=targets,logical_bytes=sum(r.get('bytes',0) for t in targets for r in t['manifest']),before_free_bytes=free())
 resume.write_text(json.dumps(d,indent=2)+'\n');print(json.dumps(dict(resume_plan=str(resume.relative_to(BASE)),sha256=digest(resume),remaining_targets=len(targets),remaining_logical_bytes=d['logical_bytes'])))
else:
 assert args.resume_plan_sha256 and digest(resume)==args.resume_plan_sha256
 frozen=json.loads(resume.read_text());assert targets==frozen['targets'] and digest(journal)==frozen['previous_action_journal_sha256'] and digest(rp)==frozen['request_sha256']
 before=free();permissions={};actions=rp.with_suffix('.resume.actions.jsonl')
 with actions.open('x') as log:
  for t in targets:
   path=safe(t['path'])
   for r in sorted(t['identities'],key=lambda r:(r['path'].count('/'),r['path'])):
    if not stat.S_ISDIR(r['type']) or r['mode']&stat.S_IWUSR:continue
    member=path if r['path']=='.' else path/r['path'];assert ident(member)=={k:v for k,v in r.items() if k!='path'}
    mode=r['mode']|stat.S_IWUSR;os.chmod(member,mode);permissions[(t['path'],r['path'])]=mode
    log.write(json.dumps(dict(action='owner-write-on-disposable-directory',target=t['path'],member=r['path'],old_mode=r['mode'],new_mode=mode,dev=r['dev'],inode=r['inode']))+'\n');log.flush();os.fsync(log.fileno())
   for r in sorted(t['identities'],key=lambda r:(r['path'].count('/'),r['path']!='.',r['path']),reverse=True):
    member=path if r['path']=='.' else path/r['path'];now=ident(member);expected={k:v for k,v in r.items() if k!='path'}
    if (t['path'],r['path']) in permissions:expected['mode']=permissions[(t['path'],r['path'])]
    fields=('dev','inode','uid','gid','mode','flags','type') if stat.S_ISDIR(r['type']) else tuple(now)
    assert all(now[k]==expected[k] for k in fields),'Action-time remaining member changed'
    os.rmdir(member) if stat.S_ISDIR(r['type']) else os.unlink(member)
    log.write(json.dumps(dict(action='deleted',target=t['path'],member=r['path'],dev=r['dev'],inode=r['inode']))+'\n')
  log.flush();os.fsync(log.fileno())
 receipt=dict(schema=1,state='deleted-authorized-reviewed-exact-batch-resumed',original_plan_sha256=digest(pp),resume_plan_sha256=digest(resume),paths=[t['path'] for t in plan['targets']],logical_bytes_removed=plan['logical_bytes'],logical_bytes_removed_in_resume=frozen['logical_bytes'],before_free_bytes=before,after_free_bytes=free(),global_free_space_delta=free()-before,original_plan_before_free_bytes=plan['before_free_bytes'],attribution='Global observed changes include concurrent tasks/APFS sharing; approved removed path bytes are separate.',completed_utc=utc())
 rp.with_suffix('.completed.json').write_text(json.dumps(receipt,indent=2)+'\n');print(json.dumps(receipt))
