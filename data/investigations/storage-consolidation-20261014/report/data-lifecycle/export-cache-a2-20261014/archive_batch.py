#!/usr/bin/env python3
"""Archive, restore, independently verify, then same-volume move one assigned compiler-output batch."""
import ctypes,hashlib,importlib.util,json,os,stat,subprocess,sys,time
from pathlib import Path
BASE=Path('~/Documents/Dev/BalloonSpace')
R=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-a2-20261014'
Q=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-a2-20261014/execution-plan.json'
DEPRECATED=BASE/'__deprecated/export-cache-a2-reviewed-20261014'
HELPER=BASE/'data/investigations/storage-consolidation-20261014/root/archive_verified.py'
spec=importlib.util.spec_from_file_location('migrate',BASE/'data/investigations/storage-consolidation-20261014/root/migrate.py')
migrate=importlib.util.module_from_spec(spec);spec.loader.exec_module(migrate)
lib=ctypes.CDLL(None,use_errno=True)
lib.listxattr.argtypes=[ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_int];lib.listxattr.restype=ctypes.c_ssize_t
lib.getxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];lib.getxattr.restype=ctypes.c_ssize_t
lib.acl_get_file.argtypes=[ctypes.c_char_p,ctypes.c_int];lib.acl_get_file.restype=ctypes.c_void_p
ACL_LINK=getattr(lib,'acl_get_link_np',None)
if ACL_LINK is not None: ACL_LINK.argtypes=[ctypes.c_char_p,ctypes.c_int];ACL_LINK.restype=ctypes.c_void_p
lib.acl_free.argtypes=[ctypes.c_void_p];lib.acl_free.restype=ctypes.c_int
def ck(n):
 if n<0:raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()))
 return n
def xattrs(p):
 n=ck(lib.listxattr(os.fsencode(p),None,0,1));b=ctypes.create_string_buffer(n);got=ck(lib.listxattr(os.fsencode(p),b,n,1)) if n else 0
 names=[x.decode() for x in b.raw[:got].split(b'\0') if x] if n else []
 out={}
 for name in names:
  n=ck(lib.getxattr(os.fsencode(p),name.encode(),None,0,0,1));v=ctypes.create_string_buffer(n);got=ck(lib.getxattr(os.fsencode(p),name.encode(),v,n,0,1)) if n else 0
  out[name]=v.raw[:got]
 return out
def verify_acl_flags(roots):
 for root in roots:
  todo=[root]
  while todo:
   p=todo.pop();s=p.lstat()
   if getattr(s,'st_flags',0):raise RuntimeError(f'Nonzero file flags: {p} {s.st_flags}')
   acl=(ACL_LINK(os.fsencode(p),0x100) if ACL_LINK and stat.S_ISLNK(s.st_mode) else lib.acl_get_file(os.fsencode(p),0x100))
   if stat.S_ISLNK(s.st_mode) and ACL_LINK is None:raise RuntimeError(f'No no-follow ACL API for symlink; blocked: {p}')
   if acl:
    lib.acl_free(acl);raise RuntimeError(f'ACL found: {p}')
   attrs=xattrs(p)
   unexpected=set(attrs)-{'com.apple.FinderInfo','com.apple.TextEncoding','com.apple.macl','com.apple.provenance'}
   if unexpected:raise RuntimeError(f'Unreviewed xattr names at {p}: {sorted(unexpected)}')
   if stat.S_ISDIR(s.st_mode):todo.extend(p.iterdir())
def lsof_empty(roots):
 out=[]
 for root in roots:
  p=subprocess.run(['lsof','+D',str(root)],capture_output=True,text=True)
  lines=p.stdout.splitlines();extra=lines[1:] if lines and lines[0].startswith('COMMAND') else lines
  if p.returncode not in (0,1) or extra:raise RuntimeError(f'Open entries under {root}: {p.stdout[:1000]} {p.stderr[:1000]}')
  out.append({'path':str(root.relative_to(BASE)),'returncode':p.returncode,'stdout':p.stdout,'stderr':p.stderr,'open_entries':len(extra)})
 return out
def apply_exact_mtimes(restore_root,items):
 for item in items:
  member=restore_root/item['member_root']
  for row in item['manifest']:
   p=member if row['path']=='.' else member/row['path']
   os.utime(p,ns=(row['mtime_ns'],row['mtime_ns']),follow_symlinks=False)
def compare_tree(source,restored,rows):
 got=migrate.manifest(restored)
 expected=[{k:v for k,v in r.items() if k not in ('dev','inode')} for r in rows]
 actual=[{k:v for k,v in r.items() if k not in ('dev','inode')} for r in got]
 if expected!=actual:raise RuntimeError('Independent restored manifest mismatch')
 for row in rows:
  a=source if row['path']=='.' else source/row['path'];b=restored if row['path']=='.' else restored/row['path']
  xa=xattrs(a);xb=xattrs(b)
  if xa!=xb:raise RuntimeError(f'xattr mismatch at {a}')
  if (a.lstat().st_uid,a.lstat().st_gid)!=(504,20) or (b.lstat().st_uid,b.lstat().st_gid)!=(504,20):raise RuntimeError(f'owner mismatch {a}')
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for z in iter(lambda:f.read(8*1024*1024),b''):h.update(z)
 return h.hexdigest()
def canonical_sha(value):
 return hashlib.sha256(json.dumps(value,sort_keys=True,separators=(',',':')).encode()).hexdigest()
def xattr_summary(root):
 out=[];todo=[root]
 while todo:
  p=todo.pop();st=p.lstat();vals=xattrs(p)
  if getattr(st,'st_flags',0):raise RuntimeError(f'File flags changed during move: {p}')
  out.append({'path':'.' if p==root else str(p.relative_to(root)),'attrs':{k:{'bytes':len(v),'sha256':hashlib.sha256(v).hexdigest()} for k,v in sorted(vals.items())}})
  if stat.S_ISDIR(st.st_mode):todo.extend(sorted(p.iterdir(),reverse=True))
 return out
def move_tree(src,dst):
 if dst.exists() or dst.is_symlink():raise RuntimeError(f'No overwrite: {dst}')
 dst.parent.mkdir(parents=True,exist_ok=True)
 if src.lstat().st_dev!=dst.parent.stat().st_dev:raise RuntimeError(f'Cross-volume move blocked: {src}')
 before=migrate.manifest(src);xa=xattr_summary(src)
 os.rename(src,dst)
 after=migrate.manifest(dst);xb=xattr_summary(dst)
 if before!=after or xa!=xb:raise RuntimeError(f'Post-move manifest/xattr mismatch: {dst}')
 return {'entry_count':len(before),'logical_bytes':sum(x.get('bytes',0) for x in before),'manifest_sha256':canonical_sha(before),'xattr_manifest_sha256':canonical_sha(xa),'same_volume':True}


def main(idx):
 ass=json.loads((R/'execution-plan.json').read_text());queue=json.loads(Q.read_text())
 batch=ass['batch_plan'][idx]
 assignment=json.loads((R/'assignment.json').read_text())
 registry_path=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-b-20261014/topic-ownership.json'
 registry_sha=hashlib.sha256(registry_path.read_bytes()).hexdigest()
 if registry_sha!=assignment['ownership_registry_sha256']:raise RuntimeError('Pinned ownership registry SHA changed')
 topic=batch['topic'].split('/')[-1]
 ownership_path=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-b-20261014/topic-ownership.json'
 if ownership_path.exists():
  ownership=json.loads(ownership_path.read_text())
  if hashlib.sha256(ownership_path.read_bytes()).hexdigest()!=assignment['ownership_registry_sha256']:raise RuntimeError('Pinned ownership registry SHA changed')
  if ownership.get('schema')!=1 or not isinstance(ownership.get('owners'),dict):raise RuntimeError(f'Invalid topic ownership registry; refusing mutation: {ownership_path}')
  owner=ownership['owners'].get(batch['topic'],'B')
  if owner not in ('B','A2'):raise RuntimeError(f'Invalid owner {owner!r} for {batch["topic"]}; refusing mutation')
  if owner!='A2':
   print(json.dumps({'label':None,'state':'deferred','topic':batch['topic'],'owner':owner}),flush=True)
   return
 if batch['topic'] not in json.loads((R/'assignment.json').read_text())['exact_topics']:raise RuntimeError('Topic outside exact A2 assignment')
 if idx not in json.loads((R/'assignment.json').read_text())['execution_indices']:raise RuntimeError('Index outside exact A2 assignment')
 if any('/__deprecated/' in p or p.endswith('/__deprecated') for p in batch['paths']):raise RuntimeError('Nested deprecated owner path excluded')
 if any('notes-core-native-20261014' in p or 'notes-core-timing-20261014' in p for p in batch['paths']):raise RuntimeError('Excluded active Notes Core path')
 if batch['logical_bytes']>3*1024**3:raise RuntimeError('Batch exceeds 3 GiB limit')
 label=f"export-cache-a2-{topic[:36]}-b{batch['batch_sequence']:02d}-{hashlib.sha256((batch['topic']+str(batch['batch_sequence'])).encode()).hexdigest()[:7]}"
 status=R/f'batch-{label}.json'
 if status.exists():
  old=json.loads(status.read_text())
  if old.get('state')=='completed':print(json.dumps({'label':label,'state':'already-completed'}));return
 sources=[BASE/p for p in batch['paths']]
 if len(set(sources))!=len(sources):raise RuntimeError('Duplicate source roots')
 for a in sources:
  if a.is_symlink():raise RuntimeError(f'Source root is symlink; exact root must be lstat directory: {a}')
  if not a.is_relative_to(BASE/'data/exports'):raise RuntimeError(f'Source outside assigned exports root: {a}')
  for b in sources:
   if a!=b and a in b.parents:raise RuntimeError(f'Overlapping roots: {a} / {b}')
 if any(not p.exists() or not p.is_dir() for p in sources):raise RuntimeError('Missing/non-directory source')
 verify_acl_flags(sources)
 lsof_before=lsof_empty(sources)
 free=os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize
 ctrl=BASE/'data/archives'/label
 rest=BASE/'data/investigations/storage-consolidation-20261014/root/restoration'/label
 archive_ready=(ctrl/'source-manifest.json').exists() and (ctrl/'verification.json').exists() and rest.is_dir()
 if free<5.5*1024**3 and not archive_ready:raise RuntimeError(f'Assigned 5.5 GiB reserve failed: {free}')
 orig=R/'assignment.json';qitems={x['path']:x for x in json.loads((R/'candidate-classification.json').read_text())['rows']}
 ident=[{'path':p,'source_identity':qitems[p].get('source_identity'),'toolchain_profile_identity':qitems[p].get('source_identity_detail'),'recovery':qitems[p].get('recovery'),'recovery_assessment':qitems[p].get('recovery_assessment'),'lifecycle':qitems[p].get('lifecycle'),'disposition_class':qitems[p].get('disposition_class'),'rebuildability':qitems[p].get('rebuildability')} for p in batch['paths']]
 record={'schema':1,'label':label,'topic':batch['topic'],'batch_sequence':batch['batch_sequence'],'queue_batch_indices':batch.get('queue_batch_indices',[idx]),'source_roots':batch['paths'],'logical_bytes_queue':batch['logical_bytes'],'candidate_count':len(batch['paths']),'queue_sha256':ass['queue_sha256'],'identity_evidence':ident,'state':'archiving','started_utc':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime())}
 if not archive_ready:
  status.write_text(json.dumps(record,indent=2)+'\n')
  cmd=[sys.executable,str(HELPER),label,*batch['paths'],'--project-relative','--preserve-known-xattrs','--allow-reviewed-macl','--allow-reviewed-provenance','--min-free-gib=5.5']
  subprocess.run(cmd,cwd=BASE,check=True)
 data=json.loads((ctrl/'source-manifest.json').read_text())
 if not rest.is_dir():raise RuntimeError('Restore copy missing')
 apply_exact_mtimes(rest,data['items'])
 for item in data['items']:
  src=BASE/item['source'];rst=rest/item['member_root']
  original=migrate.manifest(src)
  if original!=item['manifest']:raise RuntimeError(f'Source changed during archive: {src}')
  compare_tree(src,rst,item['manifest'])
 verify_acl_flags(sources+[rest/p['member_root'] for p in data['items']])
 lsof_after=lsof_empty(sources)
 # Re-read controls and hashes before retirement eligibility.
 verify=json.loads((ctrl/'verification.json').read_text())
 if not (verify['xz_integrity'] and verify['member_hash_verification'] and verify['full_restore'] and verify['extended_attributes_preserved']):raise RuntimeError('Archive helper receipt incomplete')
 free_before_moves=os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize
 if free_before_moves<5.5*1024**3:
  record.update(state='verified_pending_move',archive=str((ctrl/(label+'.tar.xz')).relative_to(BASE)),archive_sha256=sha(ctrl/(label+'.tar.xz')),controls=[str((ctrl/n).relative_to(BASE)) for n in ('README.md','source-manifest.json','verification.json','SHA256SUMS','restore_xattrs.py') if (ctrl/n).exists()],restore_verification='full extract; xz and all member hashes; independent file type/mode/uid/gid/hash/exact-nanosecond-mtime/xattr comparison passed',lsof_before=lsof_before,lsof_after=lsof_after,verified_free_bytes=free_before_moves,blocker='A2 assigned 5.5 GiB free-space floor; source remains in place')
  status.write_text(json.dumps(record,indent=2)+'\n')
  print(json.dumps({'label':label,'state':'verified_pending_move','free_gib':round(free_before_moves/1024**3,2)}),flush=True)
  return
 moves=[]
 for item in data['items']:
  src=BASE/item['source']; rel=Path(item['source']); dst=DEPRECATED/label/'source'/rel.relative_to('data/exports')
  source_move=move_tree(src,dst)
  moves.append({'kind':'source','from':item['source'],'to':str(dst.relative_to(BASE)),**source_move})
  rst=rest/item['member_root'];rdst=DEPRECATED/label/'restore'/rel.relative_to('data/exports')
  restore_move=move_tree(rst,rdst)
  moves.append({'kind':'verified_restore_copy','from':str(rst.relative_to(BASE)),'to':str(rdst.relative_to(BASE)),**restore_move})
 # Final post-move checks for xattrs and exact manifest equality.
 for item in data['items']:
  rel=Path(item['source']).relative_to('data/exports')
  src=DEPRECATED/label/'source'/rel;rst=DEPRECATED/label/'restore'/rel
  compare_tree(src,rst,item['manifest'])
 verify_acl_flags([DEPRECATED/label/'source'/Path(x['source']).relative_to('data/exports') for x in data['items']]+[DEPRECATED/label/'restore'/Path(x['source']).relative_to('data/exports') for x in data['items']])
 record.update(state='completed',archive=str((ctrl/(label+'.tar.xz')).relative_to(BASE)),archive_sha256=sha(ctrl/(label+'.tar.xz')),controls=[str((ctrl/n).relative_to(BASE)) for n in ('README.md','source-manifest.json','verification.json','SHA256SUMS','restore_xattrs.py') if (ctrl/n).exists()],restore_verification='full extract; xz and all member hashes; independent file type/mode/uid/gid/hash/exact-nanosecond-mtime/xattr comparison passed',lsof_before=lsof_before,lsof_after=lsof_after,moves=moves,completed_utc=time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()))
 status.write_text(json.dumps(record,indent=2)+'\n')
 print(json.dumps({'label':label,'state':'completed','logical_bytes':sum(r.get('bytes',0) for x in data['items'] for r in x['manifest']),'roots':len(data['items']),'archive':record['archive'],'free_gib':round(os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize/1024**3,2)}),flush=True)
if __name__=='__main__':main(int(sys.argv[1]))
