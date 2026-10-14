#!/usr/bin/env python3
"""Move exact redundant evidence files after pinned archive/full-restore proof; never delete."""
import datetime,hashlib,json,os,subprocess,sys
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
BASE=ROOT/'data/investigations/storage-consolidation-20261014'
OUT=BASE/'worktree-lifecycle/forensic-evidence-retirement'
ARC=ROOT/'data/archives/worktree-conservation-20261014'
DEST=ROOT/'__deprecated/storage-consolidation-20261014/worktree-forensic-evidence'
AI=ROOT/'data/archives/gitai-current-preservation-20261014/recovery-recipes'
sys.path.insert(0,str(AI));import capture_source_metadata as cap;import apply_source_metadata as apply
FROZEN='a6a92e3160ea91aea59e5145a04b7626cd074f78c396c75786d8443bedd4e890'
FROZEN_MEMBERS='c8062376715ed1c14d5a8d8c6573dc6ff4fc558a8cb97cadeec2486045ff0863'
SELECTION_SHA='8443227bfb00673836d83be1591bb1dfde405e1c5e2df10d7ff23bcf310c289d'
SELECTED_COUNT=496
SELECTED_BYTES=341982307
def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def open_dir_chain(path):
 fd=os.open('/',cap.DIR_FLAGS)
 try:
  for part in Path(path).parts[1:]:
   nextfd=os.open(part,cap.DIR_FLAGS,dir_fd=fd);os.close(fd);fd=nextfd
  return fd
 except Exception:os.close(fd);raise
def mkdir_under(root,relative):
 fd=open_dir_chain(root)
 try:
  for part in Path(relative).parts:
   if part in {'','.'}:continue
   if part=='..':raise RuntimeError('Destination escaped disposable namespace')
   try:os.mkdir(part,mode=0o700,dir_fd=fd)
   except FileExistsError:pass
   nextfd=os.open(part,cap.DIR_FLAGS,dir_fd=fd);os.close(fd);fd=nextfd
  return fd
 except Exception:os.close(fd);raise
def write_new(path,content):
 parent=open_dir_chain(path.parent)
 try:fd=os.open(path.name,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600,dir_fd=parent)
 finally:os.close(parent)
 with os.fdopen(fd,'w') as f:f.write(content);f.flush();os.fsync(f.fileno())
def metadata_norm(row,with_ctime=False):
 n=apply._normalize_for_compare(row);n.pop('atime_ns',None);v=row.get('lstat_after') or row.get('after') or row
 n.update(inode=v['inode'],device=v['device'],bytes=v['size_bytes'],type=v['type'],nlink=v['nlink'])
 if with_ctime:n['ctime_ns']=v['ctime_ns']
 return n
def sha(p):
 parent=open_dir_chain(p.parent)
 try:fd=os.open(p.name,cap.FILE_FLAGS,dir_fd=parent)
 finally:os.close(parent)
 h=hashlib.sha256()
 with os.fdopen(fd,'rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
def capture(p):
 row=cap.capture_path_nofollow(p);before=metadata_norm(row,True)
 if before['type']!='regular_file':raise RuntimeError('Exact candidate is no longer a regular file')
 parent=open_dir_chain(p.parent)
 try:fd=os.open(p.name,cap.FILE_FLAGS,dir_fd=parent)
 finally:os.close(parent)
 h=hashlib.sha256()
 with os.fdopen(fd,'rb') as f:
  if metadata_norm(cap.capture_fd(f.fileno()),True)!=before:raise RuntimeError('Opened nofollow source differs from pinned metadata/inode')
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
  if metadata_norm(cap.capture_fd(f.fileno()),True)!=before:raise RuntimeError('Source FD changed while hashing')
 if metadata_norm(cap.capture_path_nofollow(p),True)!=before:raise RuntimeError('Source pathname changed while hashing')
 n=metadata_norm(row);n['sha256']=h.hexdigest()
 return row,n
def handles(paths):
 r=subprocess.run(['/usr/sbin/lsof','-nP','-Fpcafn','--']+[str(x) for x in paths],capture_output=True,text=True)
 v={'utc':utc(),'exit':r.returncode,'stdout':r.stdout,'stderr':r.stderr,'exact_paths':len(paths)}
 if r.returncode!=1 or r.stdout or r.stderr:raise RuntimeError('Any exact candidate handle or failed inspection blocks move')
 return v
def main():
 if sys.argv[1:]!=['--root-stage10-pins-released']:raise RuntimeError('Explicit root pin-release phase argument required')
 if os.path.lexists(DEST) or any(os.path.lexists(OUT/n) for n in ['proof.json','original-metadata.json','after-metadata.json','plan.json','journal.jsonl']):raise RuntimeError('Existing destination/receipt must never be overwritten')
 if sha(OUT/'selection-draft.json')!=SELECTION_SHA:raise RuntimeError('Exact selected/retained set SHA changed')
 selection=json.loads((OUT/'selection-draft.json').read_text());rows=selection['selected']
 if len(rows)!=SELECTED_COUNT or sum(x['bytes'] for x in rows)!=SELECTED_BYTES or len({x['source_path'] for x in rows})!=SELECTED_COUNT or {x['source_path'] for x in rows}&{x['source_path'] for x in selection['retained']}:raise RuntimeError('Exact selected count/bytes/set closure failed')
 archive=ARC/'final-evidence-and-recipes.tar.xz';mp=ARC/'final-evidence-and-recipes-members.json'
 proof=json.loads((BASE/'worktree-lifecycle/final-evidence-restoration-proof.json').read_text())
 if sha(archive)!=FROZEN or sha(mp)!=FROZEN_MEMBERS or not proof.get('pass') or not proof.get('real_extraction_test') or proof['archive_sha256']!=FROZEN or proof['member_manifest_sha256']!=FROZEN_MEMBERS:raise RuntimeError('Frozen final archive and full actual restoration receipt required')
 members={x['name']:x for x in json.loads(mp.read_text())['members']};paths=[];baseline={};metadata={}
 for x in rows:
  rel=Path(x['source_path'])
  if len(rel.parts)<2 or rel.parts[0]!='worktree-lifecycle' or '..' in rel.parts:raise RuntimeError('Candidate escaped owned evidence scope')
  p=BASE/rel
  if p.is_symlink() or not p.is_file():raise RuntimeError('Selected path absent or changed type')
  m=members.get(x['archive_member'])
  if not m or (m['bytes'],m['sha256'])!=(x['bytes'],x['sha256']):raise RuntimeError('Pinned archive member mapping differs')
  original,norm=capture(p)
  if (norm['bytes'],norm['sha256'])!=(x['bytes'],x['sha256']):raise RuntimeError('Exact source byte CAS differs')
  metadata[str(rel)]=original;baseline[str(rel)]=norm;paths.append(p)
 h=handles(paths)
 write_new(OUT/'original-metadata.json',json.dumps(metadata,indent=2)+'\n')
 plan={'schema':1,'utc':utc(),'exact_files':rows,'archive_sha256':FROZEN,'member_manifest_sha256':FROZEN_MEMBERS,'actual_full_restoration_receipt':str((BASE/'worktree-lifecycle/final-evidence-restoration-proof.json').relative_to(ROOT)),'original_metadata_sha256':sha(OUT/'original-metadata.json'),'initial_handles':h,'no_new_archive_required':True,'root_owns_final_deletion':True}
 write_new(OUT/'plan.json',json.dumps(plan,indent=2)+'\n')
 fd=os.open(OUT/'journal.jsonl',os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 def trace(x):os.write(fd,(json.dumps(dict(x,utc=utc()))+'\n').encode());os.fsync(fd)
 parent=mkdir_under(ROOT,Path('__deprecated/storage-consolidation-20261014'))
 try:os.mkdir(DEST.name,mode=0o700,dir_fd=parent)
 finally:os.close(parent)
 after_metadata={}
 for x in rows:
  p=BASE/x['source_path'];q=DEST/x['source_path'];before=baseline[x['source_path']]
  current,n=capture(p)
  if n!=before or metadata_norm(current,True)!=metadata_norm(metadata[x['source_path']],True):raise RuntimeError('Source bytes/ctime/full metadata changed after preservation baseline')
  handles([p]);destination_parent=mkdir_under(DEST,Path(x['source_path']).parent);source_parent=open_dir_chain(p.parent)
  try:os.stat(q.name,dir_fd=destination_parent,follow_symlinks=False)
  except FileNotFoundError:pass
  else:os.close(source_parent);os.close(destination_parent);raise RuntimeError('Destination collision')
  trace({'state':'intent','source':str(p),'destination':str(q),'sha256':before['sha256']})
  try:os.rename(p.name,q.name,src_dir_fd=source_parent,dst_dir_fd=destination_parent)
  finally:os.close(source_parent);os.close(destination_parent)
  after,n=capture(q)
  if n!=before or p.exists():raise RuntimeError('Move changed source bytes/full nonvolatile metadata/inode/nlink')
  after_metadata[x['source_path']]=after
  trace({'state':'completed','source':str(p),'destination':str(q),'sha256':before['sha256']})
 os.close(fd)
 write_new(OUT/'after-metadata.json',json.dumps(after_metadata,indent=2)+'\n')
 write_new(OUT/'proof.json',json.dumps({'schema':1,'pass':True,'utc':utc(),'files':len(rows),'logical_bytes':sum(x['bytes'] for x in rows),'destination':str(DEST),'plan_sha256':sha(OUT/'plan.json'),'selection_sha256':SELECTION_SHA,'original_metadata_sha256':sha(OUT/'original-metadata.json'),'after_metadata_sha256':sha(OUT/'after-metadata.json'),'ctime_native_rename_effect_recorded_before_after':True,'journal_sha256':sha(OUT/'journal.jsonl'),'archive_sha256':FROZEN,'member_manifest_sha256':FROZEN_MEMBERS,'all_source_bytes_private_inode_full_nonvolatile_metadata_preserved':True,'source_atime_only_volatile_read_effect':True,'root_stage10_pins_released':True,'attributed_bytes_freed':0,'no_delete_or_git_operation':True,'current_entry_recipes_concise_receipts_retained':selection['retained']},indent=2)+'\n')
 print(json.dumps({'pass':True,'files':len(rows),'bytes':sum(x['bytes'] for x in rows)}))
if __name__=='__main__':main()
