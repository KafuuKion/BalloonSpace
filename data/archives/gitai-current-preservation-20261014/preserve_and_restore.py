#!/usr/bin/env python3
"""Opaque historical GitAI value preservation and fresh actual restoration; no source writes."""
import datetime,gzip,hashlib,importlib.util,io,json,lzma,os,re,stat,subprocess,sys,tarfile
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace');OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-preservation-74262';ARC=ROOT/'data/archives/gitai-current-preservation-20261014';BASE='74262c55adc76cdf6784121e9a0f834c40e51fee';SOURCE=ROOT/'.git/ai/working_logs'/BASE;HELPERS=ARC/'recovery-recipes'
sys.path.insert(0,str(HELPERS));import capture_source_metadata as cap;import apply_source_metadata as apply
spec=importlib.util.spec_from_file_location('meta_restore',HELPERS/'restore_metadata.py');mr=importlib.util.module_from_spec(spec);spec.loader.exec_module(mr)
FLOOR=int(5.5*2**30)
def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def free():s=os.statvfs(ROOT);return s.f_bavail*s.f_frsize
def guard(add=0):
 if free()<FLOOR+add:raise RuntimeError('User5GiB+512MiB reserve or stage allocation budget unavailable; sources remain intact.')
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
def norm(row):
 x=apply._normalize_for_compare(row);x.pop('atime_ns',None);s=row.get('lstat_after') or row;x.update(device=s['device'],inode=s['inode'],bytes=s['size_bytes'],type=s['type']);return x
def protected(rel):return cap.protected(rel)
def allowed(rel):return rel in {'.','blobs','INITIAL','CARRYOVER_CHECKPOINTS.jsonl','checkpoints.jsonl'} or bool(re.fullmatch(r'blobs/[0-9a-f]{64}',rel))
def open_dir_chain(path):
 fd=os.open('/',cap.DIR_FLAGS)
 try:
  for part in Path(path).parts[1:]:
   next_fd=os.open(part,cap.DIR_FLAGS,dir_fd=fd);os.close(fd);fd=next_fd
  return fd
 except Exception:os.close(fd);raise
def handles():
 p=subprocess.run(['/usr/sbin/lsof','-nP','-Fpcafn','+D',str(SOURCE)],capture_output=True,text=True);r={'utc':utc(),'source':str(SOURCE),'exit':p.returncode,'stdout':p.stdout,'stderr':p.stderr}
 if p.returncode!=1 or p.stdout or p.stderr:raise RuntimeError('Any source namespace handle or inspection failure blocks capture.')
 return r
def registry():
 e=dict(os.environ,GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL='/dev/null',GIT_OPTIONAL_LOCKS='0');p=subprocess.run(['/usr/bin/git','--no-optional-locks','-c','core.hooksPath=/dev/null','-c','gc.auto=0','-c','maintenance.auto=false','-C',str(ROOT),'worktree','list','--porcelain','-z'],capture_output=True,check=True,env=e);r=[]
 for block in p.stdout.split(b'\0\0'):
  row={}
  for field in block.split(b'\0'):
   key,_,value=field.partition(b' ')
   if key in {b'worktree',b'HEAD',b'branch'}:row[key.decode()]=value.decode()
  if row:r.append(row)
 active=[x for x in r if Path(x['worktree']).is_dir()]
 if any(x.get('HEAD')==BASE for x in active):raise RuntimeError('Selected historical namespace has an existing registered consumer checkout.')
 return {'utc':utc(),'registrations':r,'active_registered_roots':active,'historical_baseline_has_no_current_existing_worktree':True}
def capture():
 target=ARC/('working-log-'+BASE+'.tar.xz');manifest=ARC/('working-log-'+BASE+'-manifest.json')
 if target.exists() or manifest.exists() or (OUT/'capture-proof.json').exists():raise RuntimeError('Existing attempt/archive/manifest/proof must be inspected; never overwritten.')
 guard(2509352410+32*2**20);check=handles();reg=registry();entries={};files=[]
 def discover(p):
  rel=str(p.relative_to(SOURCE));st=p.lstat()
  if protected(rel):raise RuntimeError('Secret-named input blocks archive:'+rel)
  if not allowed(rel):raise RuntimeError('Exact reviewed namespace path schema differs; unknown input remains in place.')
  if p.is_symlink() or not(p.is_dir() or p.is_file()):raise RuntimeError('Unexpected source object type; preserve in place.')
  row=cap.capture_path_nofollow(p)
  if row['lstat_after']['uid']!=os.getuid() or row['lstat_after']['gid']!=20:raise RuntimeError('Unexpected source ownership requires specific restorer.')
  entries[rel]={'metadata':row}
  if p.is_file():files.append((p,rel,st.st_size))
  else:
   for child in sorted(p.iterdir()):discover(child)
 discover(SOURCE)
 if len(files)!=1624 or sum(n for _,_,n in files)!=2509352410:raise RuntimeError('Source file set/size differs from reviewed selected namespace.')
 class Reader:
  def __init__(self,fd):self.fd=fd;self.h=hashlib.sha256();self.n=0
  def read(self,n=-1):
   guard();b=self.fd.read(n);self.h.update(b);self.n+=len(b);return b
 source_fd=open_dir_chain(SOURCE)
 if norm(cap.capture_fd(source_fd))!=norm(entries['.']['metadata']):raise RuntimeError('Pinned namespace root descriptor differs.')
 with target.open('xb') as raw,lzma.LZMAFile(raw,'w',preset=9) as xz,tarfile.open(fileobj=xz,mode='w|',format=tarfile.PAX_FORMAT) as tar:
  for i,(p,rel,n) in enumerate(files):
   guard();before=norm(cap.capture_path_nofollow(p))
   if before!=norm(entries[rel]['metadata']):raise RuntimeError('Source metadata CAS changed before body capture.')
   info=tarfile.TarInfo('payload/'+rel);info.size=n;info.mode=0o600;info.uid=os.getuid();info.gid=os.getgid();info.mtime=0
   parent_fd,leaf=cap.nofollow_open(source_fd,rel)
   try:body_fd=os.open(leaf,os.O_RDONLY|os.O_NOFOLLOW,dir_fd=parent_fd)
   finally:os.close(parent_fd)
   if norm(cap.capture_fd(body_fd))!=before:os.close(body_fd);raise RuntimeError('Opened nofollow file differs from pinned source metadata/identity.')
   with os.fdopen(body_fd,'rb') as f:
    r=Reader(f);tar.addfile(info,r)
    if norm(cap.capture_fd(f.fileno()))!=before:raise RuntimeError('Source opened FD body/metadata changed during capture.')
   if r.n!=n or norm(cap.capture_path_nofollow(p))!=before:raise RuntimeError('Source pathname no longer maps to pinned FD identity after capture.')
   if p.parent.name=='blobs' and re.fullmatch('[0-9a-f]{64}',p.name) and r.h.hexdigest()!=p.name:raise RuntimeError('GitAI blob content does not match its filename ID.')
   entries[rel].update(sha256=r.h.hexdigest(),bytes=n)
   if i%100==0:print(json.dumps({'captured_files':i+1,'free_bytes':free()}),flush=True)
  document={'schema':1,'source':str(SOURCE),'base_commit':BASE,'captured_utc':utc(),'opaque_no_prompt_or_transcript_interpretation':True,'source_original_metadata':entries,'file_count':len(files),'logical_regular_bytes':sum(n for _,_,n in files),'secret_named_paths':[],'initial_source_handles':check,'current_registry':reg,'future_historical_use_requires_rehydrate_before_checkout_or_gitai_reset':True}
  data=json.dumps(document,separators=(',',':')).encode();info=tarfile.TarInfo('metadata.json');info.size=len(data);info.mode=0o600;info.mtime=0;tar.addfile(info,io.BytesIO(data))
 os.close(source_fd)
 document.update(archive=str(target.relative_to(ROOT)),archive_bytes=target.stat().st_size,archive_sha256=sha(target),compression='xz preset9',source_filesystem_mutation_performed=False,source_atime_read_effects_preserved_as_normative_original_metadata=True)
 manifest.write_text(json.dumps(document,indent=2)+'\n');(OUT/'capture-proof.json').write_text(json.dumps({'schema':1,'pass':True,'utc':utc(),'archive':document['archive'],'archive_sha256':document['archive_sha256'],'archive_bytes':document['archive_bytes'],'manifest':str(manifest.relative_to(ROOT)),'manifest_sha256':sha(manifest),'opaque_files':len(files),'logical_bytes':document['logical_regular_bytes'],'source_write_or_move':False,'source_current_registry_not_consuming_baseline':reg,'handles':check},indent=2)+'\n');print(json.dumps({'capture_pass':True,'archive_bytes':document['archive_bytes'],'archive_sha256':document['archive_sha256']}),flush=True)
def restore(destination=None):
 target=ARC/('working-log-'+BASE+'.tar.xz');manifest=ARC/('working-log-'+BASE+'-manifest.json');m=json.loads(manifest.read_text());guard(m['logical_regular_bytes']+32*2**20)
 if sha(target)!=m['archive_sha256']:raise RuntimeError('Frozen archive SHA mismatch.')
 dest=Path(os.path.abspath(destination)) if destination else ROOT/'data/investigations/storage-consolidation-20261014/gitai-preservation-74262/restored-working-log'
 if not dest.is_relative_to(ROOT/'data') or dest==SOURCE:raise RuntimeError('Only a NEW project-data recovery namespace is accepted, never original .git.')
 proofpath=dest.parent/(dest.name+'-restoration-proof.json') if destination else OUT/'restoration-proof.json'
 if proofpath.exists():raise RuntimeError('Restore proof already exists; never overwrite historical receipts.')
 parent_fd=open_dir_chain(dest.parent)
 try:
  os.mkdir(dest.name,mode=0o700,dir_fd=parent_fd);dest_fd=os.open(dest.name,cap.DIR_FLAGS,dir_fd=parent_fd)
 finally:os.close(parent_fd)
 if (os.fstat(dest_fd).st_dev,os.fstat(dest_fd).st_ino)!=(dest.lstat().st_dev,dest.lstat().st_ino):raise RuntimeError('Destination nofollow descriptor differs from literal project path.')
 os.close(dest_fd);entries=m['source_original_metadata'];seen=set()
 with tarfile.open(target,'r|xz') as tar:
  for member in tar:
   if member.name=='metadata.json':
    document=json.load(tar.extractfile(member))
    if document['source_original_metadata']!=entries:raise RuntimeError('Internal full metadata differs from external manifest.')
    continue
   if not member.isfile() or not member.name.startswith('payload/') or any(x in {'','.','..'} for x in member.name.split('/')):raise RuntimeError('Unexpected archive member.')
   rel=member.name.removeprefix('payload/');row=entries.get(rel)
   if not row or 'sha256' not in row or rel in seen or not allowed(rel) or protected(rel):raise RuntimeError('Unexpected or duplicate restored body.')
   p=dest/rel;p.parent.mkdir(parents=True,exist_ok=True);h=hashlib.sha256();n=0
   with tar.extractfile(member) as f,p.open('xb') as out:
    for b in iter(lambda:f.read(1048576),b''):guard();out.write(b);h.update(b);n+=len(b)
    out.flush();os.fsync(out.fileno())
   if h.hexdigest()!=row['sha256'] or n!=row['bytes']:raise RuntimeError('Actual restored body hash/size differs.')
   result=mr.restore_metadata(p,row['metadata'])
   if result['blockers'] or result['mismatches']:raise RuntimeError('Full restored file macOS metadata mismatch.')
   if p.stat().st_ino==row['metadata']['lstat_after']['inode'] or p.stat().st_nlink!=1:raise RuntimeError('Restored body is not private new inode.')
   seen.add(rel)
 for rel,row in sorted(entries.items(),key=lambda x:x[0].count('/'),reverse=True):
  if row['metadata']['lstat_after']['type']=='directory':
   p=dest if rel=='.' else dest/rel;p.mkdir(parents=True,exist_ok=True);result=mr.restore_metadata(p,row['metadata'])
   if result['blockers'] or result['mismatches']:raise RuntimeError('Full restored directory metadata mismatch.')
 if seen!={k for k,v in entries.items() if 'sha256' in v}:raise RuntimeError('Actual restored file sets differ.')
 source_current=registry();actual_paths={'.'}|{str(p.relative_to(dest)) for p in dest.rglob('*')}
 if actual_paths!=set(entries):raise RuntimeError('Full restored present pathsets differ.')
 metadata_checks=[]
 for rel,row in entries.items():
  p=dest if rel=='.' else dest/rel;actual=apply._normalize_for_compare(cap.capture_path_nofollow(p));wanted=apply._normalize_for_compare(row['metadata']);actual.pop('atime_ns');wanted.pop('atime_ns')
  if actual!=wanted:raise RuntimeError('Independent-pass prerequisite: full nonvolatile metadata equality failed.')
  os.utime(p,ns=(apply._normalize_for_compare(row['metadata'])['atime_ns'],wanted['mtime_ns']),follow_symlinks=False);s=p.lstat()
  if s.st_atime_ns!=apply._normalize_for_compare(row['metadata'])['atime_ns'] or s.st_mtime_ns!=wanted['mtime_ns']:raise RuntimeError('Immediate exact archived timestamps failed.')
  metadata_checks.append({'path':rel,'full_nonvolatile_metadata_equal':True,'immediate_archived_times_equal':True,'new_inode':s.st_ino,'source_inode':row['metadata']['lstat_after']['inode']})
 proof={'schema':1,'pass':True,'utc':utc(),'archive':m['archive'],'archive_sha256':m['archive_sha256'],'archive_bytes':m['archive_bytes'],'manifest_sha256':sha(manifest),'actual_restore_directory':str(dest),'files':len(seen),'present_entries':len(entries),'logical_regular_bytes':m['logical_regular_bytes'],'all_actual_restored_body_hashes_pathsets_mode_uidgid_birth_mtime_flags_acl_xattrs_equal':True,'all_private_inode_nlink_proofs_pass':True,'immediate_per_entry_original_atime_mtime_ns_proofs_pass':True,'metadata_checks':metadata_checks,'source_write_move_delete_performed':False,'source_current_registry':source_current,'source_current_handles':handles() if SOURCE.exists() else {'source_namespace_absent_after_cold_preservation':True},'all_source_opaque_values_preserved':True,'current_two_linked_namespaces_untouched':True,'manual_historical_rehydrate_gate_required':True}
 proofpath.write_text(json.dumps(proof,indent=2)+'\n');print(json.dumps({'actual_restore_pass':True,'files':len(seen),'entries':len(entries),'bytes':m['logical_regular_bytes']}),flush=True)
if __name__=='__main__':
 if sys.argv[1:] == ['capture']:capture()
 elif sys.argv[1:] == ['restore']:restore()
 elif len(sys.argv)==4 and sys.argv[1:3]==['restore','--destination']:restore(sys.argv[3])
 else:raise SystemExit('Use capture or restore; neither modifies original .git or invokes GitAI.')
