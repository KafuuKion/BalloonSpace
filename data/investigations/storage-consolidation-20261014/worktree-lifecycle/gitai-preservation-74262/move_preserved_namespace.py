#!/usr/bin/env python3
"""Traceable same-volume move of fully preserved cold GitAI log; never delete or run GitAI."""
import datetime,gzip,hashlib,importlib.util,json,os,subprocess,sys
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace');BASE='74262c55adc76cdf6784121e9a0f834c40e51fee'
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-preservation-74262'
ARC=ROOT/'data/archives/gitai-current-preservation-20261014';SOURCE=ROOT/'.git/ai/working_logs'/BASE
DEST=ROOT/'__deprecated/storage-consolidation-20261014/gitai-cold-manual-gate/largest-74262'/BASE
IMAGESOURCE=OUT/'restored-working-log';IMAGEDEST=ROOT/'__deprecated/storage-consolidation-20261014/gitai-restoration-tests/largest-74262'/BASE
SPEC=importlib.util.spec_from_file_location('fs',OUT.parent/'forensic-evidence-retirement/move_exact_evidence.py');fs=importlib.util.module_from_spec(SPEC);SPEC.loader.exec_module(fs)
cap=fs.cap;apply=fs.apply
ARCHIVE_SHA='f4adb827d4a124de4aadd93eed9a3ac6f40ed1cdc28f17a078fb1c705f406919'
MANIFEST_SHA='0d41a16b8d40d37697f4f8ccb315cc1a5d49c2cdc40b2da8154118a1bb6b4760'
CLASSIFICATION_SHA='7959aae7eabc06baf56c3bfe4c50a12d87dcbd5ca9d61e14d5c29d9c005338cf'
PROTECTED_PATHS=['.git/ai/working_logs/old-9f522118d112e7e8c8a06929be09fa0f0227ae3e', '.git/ai/worktrees/BalloonSpace1/working_logs/old-25194b56187da64d278822f9ee1eaa534db09014', '.git/ai/worktrees/BalloonSpace3/working_logs/54dc3587914eb44700b18d8eed6c373c5f2307f4', '.git/ai/worktrees/BalloonSpace4/working_logs/e9a6fbc7f6b36b8000525e826197a1bd56e879d4', '.git/ai/worktrees/BalloonSpace4/working_logs/old-8c08d0eac4386e18d275c486229f72d4c051cb71', '.git/ai/worktrees/BalloonSpace5/working_logs/old-8b924bec58a4389c9edfa8d61f2deb7f0c79ce29', '.git/ai/worktrees/BalloonSpace6/working_logs/old-42fb2b0f98d4205419b01b1ad6f4dfe957bccd8a']
def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def registry():
 env=dict(os.environ,GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL='/dev/null',GIT_OPTIONAL_LOCKS='0')
 p=subprocess.run(['/usr/bin/git','--no-optional-locks','-c','core.hooksPath=/dev/null','-c','gc.auto=0','-c','maintenance.auto=false','-C',str(ROOT),'worktree','list','--porcelain','-z'],capture_output=True,check=True,env=env)
 rows=[]
 for block in p.stdout.split(b'\0\0'):
  row={}
  for field in block.split(b'\0'):
   k,_,v=field.partition(b' ')
   if k in {b'worktree',b'HEAD',b'branch'}:row[k.decode()]=v.decode()
  if row:rows.append(row)
 if any(r.get('HEAD')==BASE and Path(r['worktree']).is_dir() for r in rows):raise RuntimeError('Historical namespace now has an existing checkout consumer')
 return rows
def handles(root):
 p=subprocess.run(['/usr/sbin/lsof','-nP','-Fpcafn','+D',str(root)],capture_output=True,text=True)
 if p.returncode!=1 or p.stdout or p.stderr:raise RuntimeError('Namespace handle or inspection failure blocks move')
 return {'utc':utc(),'path':str(root),'exit':p.returncode,'stdout':p.stdout,'stderr':p.stderr}
def lock_receipt():
 p=ROOT/'.git/ai/locks'/('post-commit-'+BASE+'.lock')
 row,n=fs.capture(p)
 if n['bytes']!=0:raise RuntimeError('Historical post-commit lock has unknown nonempty state')
 h=fs.handles([p])
 return {'path':str(p),'metadata':row,'norm':n,'zero_handles':h}
def snapshot(root,expected=None,source_identity=False):
 rows={};names={'.'};fd=fs.open_dir_chain(root)
 def walk(dirfd,rel):
  for name in os.listdir(dirfd):
   child=name if rel=='.' else rel+'/'+name;s=os.stat(name,dir_fd=dirfd,follow_symlinks=False);names.add(child)
   if __import__('stat').S_ISDIR(s.st_mode):
    nfd=os.open(name,cap.DIR_FLAGS,dir_fd=dirfd)
    try:walk(nfd,child)
    finally:os.close(nfd)
   elif not __import__('stat').S_ISREG(s.st_mode):raise RuntimeError('Unreviewed symlink or special entry blocks scoped traversal')
 try:walk(fd,'.')
 finally:os.close(fd)
 if expected is not None and names!=set(expected):raise RuntimeError('Exact namespace pathsets changed')
 for rel in sorted(names):
  p=root if rel=='.' else root/rel;r=cap.capture_path_nofollow(p);t=r['lstat_after']['type']
  if t=='regular_file':r,n=fs.capture(p)
  elif t=='directory':n=fs.metadata_norm(r)
  else:raise RuntimeError('Symlink/special object blocks historical preservation move')
  if expected is not None:
   x=expected[rel]
   if source_identity:
    original=x['metadata']['lstat_after']
    if any(n[k]!=original[v] for k,v in [('inode','inode'),('device','device'),('nlink','nlink'),('bytes','size_bytes'),('type','type')]):raise RuntimeError('Live source inode/device/nlink/type/bytes differs from frozen source archive identity')
   a=apply._normalize_for_compare(r);b=apply._normalize_for_compare(x['metadata']);a.pop('atime_ns',None);b.pop('atime_ns',None)
   if a!=b or (t=='regular_file' and (n['sha256'],n['bytes'])!=(x['sha256'],x['bytes'])):raise RuntimeError('Full frozen byte/macOS metadata comparison differs')
  rows[rel]={'metadata':r,'norm':n}
 return rows
def guard_equal(a,b):return {k:v['norm'] for k,v in a.items()}=={k:v['norm'] for k,v in b.items()}
def save(name,obj):
 path=OUT/name
 if os.path.lexists(path):raise RuntimeError('Never overwrite existing proof/snapshot')
 if name.endswith('.gz'):
  with gzip.open(path,'xb',compresslevel=9) as f:f.write(json.dumps(obj,separators=(',',':')).encode())
 else:fs.write_new(path,json.dumps(obj,indent=2)+'\n')
def protected_snapshot(classification):
 result={}
 for row in classification['rows']:
  if row['classification'] in {'current_commit_reset_context_protected','current_plain_head_protected'}:
   result[row['path']]=snapshot(ROOT/row['path'])
 if sorted(result)!=PROTECTED_PATHS:raise RuntimeError('Exact current protected context pathset differs')
 return result
def move(source,dest,baseline,journal):
 if os.path.lexists(dest):raise RuntimeError('Destination collision')
 if not guard_equal(snapshot(source),baseline):raise RuntimeError('Final source CAS differs')
 h=handles(source);parent=fs.mkdir_under(ROOT,dest.parent.relative_to(ROOT));sp=fs.open_dir_chain(source.parent)
 try:
  try:os.stat(dest.name,dir_fd=parent,follow_symlinks=False)
  except FileNotFoundError:pass
  else:raise RuntimeError('Destination entry collision')
  fs.write_new(journal,json.dumps({'state':'intent','utc':utc(),'source':str(source),'destination':str(dest),'fresh_zero_handles':h})+'\n')
  os.rename(source.name,dest.name,src_dir_fd=sp,dst_dir_fd=parent)
 finally:os.close(parent);os.close(sp)
 after=snapshot(dest)
 if not guard_equal(after,baseline) or os.path.lexists(source):raise RuntimeError('Samevolume move changed bytes/inodes/macOS metadata/nlink/pathsets')
 return after,h
def main():
 if sys.argv[1:]!=['--manual-historical-rehydrate-gate']:raise RuntimeError('Explicit approved manual historical use gate required')
 if os.path.lexists(DEST) or os.path.lexists(IMAGEDEST) or any(os.path.lexists(OUT/n) for n in ['source-before-move.json.gz','source-after-move.json.gz','source-move-intent.json','image-move-intent.json','relocation-proof.json','image-before-move.json.gz','image-after-move.json.gz','current-protected-before.json.gz','current-protected-after.json.gz']):raise RuntimeError('Existing attempt requires reconciliation, never overwrite')
 manifest=ARC/('working-log-'+BASE+'-manifest.json');archive=ARC/('working-log-'+BASE+'.tar.xz')
 if fs.sha(manifest)!=MANIFEST_SHA or fs.sha(archive)!=ARCHIVE_SHA:raise RuntimeError('Frozen archive/manifest hash differs')
 m=json.loads(manifest.read_text());review=json.loads((OUT/'independent-review/summary.json').read_text());receipt=json.loads((OUT/'restored-working-log-restoration-proof.json').read_text())
 if not review.get('pass') or not receipt.get('pass') or review['archive_sha256']!=ARCHIVE_SHA or review['manifest_sha256']!=MANIFEST_SHA or review['owner_restoration_proof_sha256']!=fs.sha(OUT/'restored-working-log-restoration-proof.json') or review['files']!=1624 or review['expected_paths']!=1626 or review['logical_regular_bytes_hashed']!=2509352410:raise RuntimeError('Exact full independent actual restoration proof required')
 if any(review.get(k)!=0 for k in ['metadata_mismatch_entries','private_inode_or_nlink_failures','body_hash_or_stability_failures','immediate_timestamp_failures']) or not review.get('all_files_new_private_inode_nlink1') or not receipt.get('all_private_inode_nlink_proofs_pass'):raise RuntimeError('Explicit independent full zero-mismatch/private inode proof required')
 if os.path.lexists(SOURCE/'.committed_as') or os.path.lexists(SOURCE/'.archived_at'):raise RuntimeError('Selected unconsumed historical state changed; reclassify instead of moving')
 classification=OUT.parent/'next-gitai-liveness/all-namespace-classification.json'
 if fs.sha(classification)!=CLASSIFICATION_SHA:raise RuntimeError('Frozen exact classification hash differs')
 cls=json.loads(classification.read_text())
 if sorted(r['path'] for r in cls['rows'] if r['classification'] in {'current_commit_reset_context_protected','current_plain_head_protected'})!=PROTECTED_PATHS:raise RuntimeError('Protected pathset differs')
 heads=registry();lock_before=lock_receipt();protected_before=protected_snapshot(cls);initial_handles=handles(SOURCE)
 entries=m['source_original_metadata'];before=snapshot(SOURCE,entries,source_identity=True);image_before=snapshot(IMAGESOURCE,entries)
 for rel,row in image_before.items():
  if row['norm']['type']=='regular_file' and (row['norm']['nlink']!=1 or row['norm']['inode']==entries[rel]['metadata']['lstat_after']['inode']):raise RuntimeError('Fresh independent restored file inode/nlink differs')
 save('source-before-move.json.gz',before);save('image-before-move.json.gz',image_before);save('current-protected-before.json.gz',protected_before)
 if lock_receipt()['norm']!=lock_before['norm']:raise RuntimeError('Historical project lock control CAS changed')
 after,source_handles=move(SOURCE,DEST,before,OUT/'source-move-intent.json');save('source-after-move.json.gz',after)
 image_after,image_handles=move(IMAGESOURCE,IMAGEDEST,image_before,OUT/'image-move-intent.json');save('image-after-move.json.gz',image_after)
 lock_after=lock_receipt()
 if lock_after['norm']!=lock_before['norm']:raise RuntimeError('Historical project lock control changed')
 protected_after=protected_snapshot(cls);save('current-protected-after.json.gz',protected_after)
 if {k:{p:r['norm'] for p,r in v.items()} for k,v in protected_before.items()}!={k:{p:r['norm'] for p,r in v.items()} for k,v in protected_after.items()} or heads!=registry():raise RuntimeError('Protected current contexts or native registration/HEAD identities changed')
 result={'schema':1,'pass':True,'utc':utc(),'source':str(SOURCE),'destination':str(DEST),'restore_image_destination':str(IMAGEDEST),'opaque_regular_files':1624,'original_logical_regular_bytes':2509352410,'archive_sha256':ARCHIVE_SHA,'manifest_sha256':MANIFEST_SHA,'independent_restore_review_sha256':fs.sha(OUT/'independent-review/summary.json'),'source_before_sha256':fs.sha(OUT/'source-before-move.json.gz'),'source_after_sha256':fs.sha(OUT/'source-after-move.json.gz'),'all_original_bytes_paths_full_nonvolatile_metadata_inodes_nlink_preserved':True,'native_registration_head_identities_unchanged':True,'seven_current_contexts_unchanged':True,'fresh_source_zero_handles':source_handles,'fresh_image_zero_handles':image_handles,'historical_root_directory_ctime_native_rename_effect_preserved_before_after':True,'atime_only_volatile_read_effect':True,'no_git_gitai_command_or_global_service_or_delete':True,'future_matching_HEAD_worktree_reset_requires_full_manual_original_path_rehydrate':True,'no_global_queued_state_claim':True,'historical_lock_control_preserved_before':lock_before,'historical_lock_control_preserved_after':lock_after,'root_owns_final_deletion':True,'attributed_bytes_freed':0}
 save('relocation-proof.json',result);print(json.dumps({'pass':True,'source_and_image_moved':True,'source_bytes':2509352410}))
if __name__=='__main__':main()
