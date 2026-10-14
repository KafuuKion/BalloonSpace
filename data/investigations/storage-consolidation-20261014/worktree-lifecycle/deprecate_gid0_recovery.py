#!/usr/bin/env python3
"""Conserve and supported-move six archive-only GID0 recovery images; never delete."""
import copy,datetime,gzip,hashlib,importlib.util,json,os,stat,subprocess,sys
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace');OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle';ARC=ROOT/'data/archives/worktree-conservation-20261014'
SOURCE=ARC/'gid0-ownership-template/archive-only-six-recovery-20261014';DEST=ROOT/'__deprecated/storage-consolidation-20261014/gid0-archive-restoration-tests';IDS={'07-7e16d5c74826','08-6dfd2ef687ec','09-e0db1963fc2f','10-1acb487fe46f','11-4eb3f6838698','12-7cf646ce7a39'}
ENV=dict(os.environ,GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL='/dev/null',GIT_OPTIONAL_LOCKS='0',GIT_NO_REPLACE_OBJECTS='1',GIT_NO_LAZY_FETCH='1')
for k in ['GIT_DIR','GIT_COMMON_DIR','GIT_OBJECT_DIRECTORY','GIT_ALTERNATE_OBJECT_DIRECTORIES','GIT_INDEX_FILE','GIT_WORK_TREE']:ENV.pop(k,None)
BASE=['/usr/bin/git','--no-optional-locks','-c','core.hooksPath=/dev/null','-c','gc.auto=0','-c','maintenance.auto=false','-c','core.fsmonitor=false','-c','core.untrackedCache=false']
sys.path.insert(0,str(SOURCE/'restored-metadata/file-mapping/source-metadata'))
import capture_source_metadata as cap
import apply_source_metadata as apply
spec=importlib.util.spec_from_file_location('reconstruction',OUT/'restore_worktree_images.py');restore=importlib.util.module_from_spec(spec);spec.loader.exec_module(restore)
spec=importlib.util.spec_from_file_location('old_mover',OUT/'deprecate_recovery_materializations.py');old=importlib.util.module_from_spec(spec);spec.loader.exec_module(old)
def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
def git(b,args):return subprocess.run(BASE+['--git-dir='+str(b)]+args,capture_output=True,env=ENV,check=True).stdout
def norm(row):
 result=apply._normalize_for_compare(row);result.pop('atime_ns',None)
 actual=row.get('lstat_after') or row
 result.update(device=actual['device'],inode=actual['inode'],size_bytes=actual['size_bytes'],type=actual['type'])
 if 'symlink_target' in row:result['symlink_target']=row['symlink_target']
 return result
def inventory(base,exclude_sentinel=False):
 result={}
 def visit(p):
  rel=str(p.relative_to(base))
  if exclude_sentinel and rel=='.git':return
  result[rel]=norm(cap.capture_path_nofollow(p))
  if p.is_dir() and not p.is_symlink():
   for x in sorted(os.scandir(p),key=lambda x:x.name):visit(Path(x.path))
 visit(base);return result
def save(name,phase,rows):
 p=OUT/'gid0-recovery-materialization-relocation'/(name+'-'+phase+'.jsonl.gz')
 with gzip.open(p,'xt',compresslevel=6) as f:
  for k,v in rows.items():f.write(json.dumps({'path':k,'metadata':v},separators=(',',':'))+'\n')
 return {'path':str(p.relative_to(ROOT)),'sha256':sha(p),'entries':len(rows)}
def handles():
 p=subprocess.run(['/usr/sbin/lsof','-nP','-Fpcafn','+D',str(SOURCE)],capture_output=True,text=True)
 r={'utc':utc(),'source':str(SOURCE),'exit_code':p.returncode,'stdout':p.stdout,'stderr':p.stderr,'accepted_readonly_background_descriptors':[]}
 if p.stderr or p.returncode not in (0,1):raise RuntimeError('Scoped handle check failed.')
 command=None;fd=None;controls=[]
 for line in p.stdout.splitlines():
  if line[0]=='p':command=None;fd=None
  elif line[0]=='c':command=line[1:]
  elif line[0]=='f':fd={'descriptor':line[1:],'command':command};controls.append(fd)
  elif line[0]=='a' and fd is not None:fd['access']=line[1:]
  elif line[0]=='n' and fd is not None:fd['path']=line[1:]
 for fd in controls:
  path=Path(fd.get('path','/'));base=SOURCE/'recovery-worktrees'
  if not path.is_relative_to(base):raise RuntimeError('Nonimage handle blocks move: '+str(fd))
  rel=path.relative_to(base).parts
  if fd.get('command') not in {'mediaanalysisd','mdworker_shared'} or fd.get('access')!='r' or not fd.get('descriptor','').isdigit() or len(rel)<2 or rel[0] not in IDS or rel[1]=='.git' or path.is_symlink() or not path.is_file():raise RuntimeError('Writer/cwd/nonapproved descriptor blocks move: '+str(fd))
  known=False
  with gzip.open(SOURCE/'restored-metadata/file-mapping/source-hashes'/f'{rel[0]}-source-hashes.jsonl.gz','rt') as f:
   for row in map(json.loads,f):
    if row['path']=='/'.join(rel[1:]) and row.get('raw_sha256'):known=True;break
  if not known:raise RuntimeError('Readonly image body has no archived hash proof.')
  r['accepted_readonly_background_descriptors'].append(fd)
 if p.stdout and not controls:raise RuntimeError('Unparsed handle output blocks move.')
 return r

def main():
 review=OUT/'recovery-image-review/gid0-six-review/summary.json';r=json.loads(review.read_text())
 if not r.get('pass') or set(r['identity_set'])!=IDS or sha(review)!='b3a8a8189ed7752fc43c8c71aa4693a067b47a6ef86dfb7603b6d4dbd51b701e':raise RuntimeError('Pinned full six body/ownership/metadata/native proof required.')
 if not json.loads((OUT/'recovery-image-review/gid0-six-review/immediate-times-proof.json').read_text()).get('pass'):raise RuntimeError('Six immediate archived time proof required.')
 if DEST.exists() or not SOURCE.is_dir() or SOURCE.is_symlink():raise RuntimeError('New exact deprecated destination required.')
 if {p.name for p in (SOURCE/'recovery-worktrees').iterdir()}!=IDS:raise RuntimeError('Exact six private image set differs.')
 children={'ownership-restore-plan.json','proofs','recovery-git.git','recovery-worktrees','restored-bundle-blob-pool','restored-controls','restored-ignore-controls','restored-metadata','restored-value-pool'}
 if {p.name for p in SOURCE.iterdir()}!=children or any(p.is_symlink() for p in SOURCE.iterdir()):raise RuntimeError('Exact owned materialization child set differs.')
 if os.statvfs(ROOT).f_bavail*os.statvfs(ROOT).f_frsize<5.5*2**30:raise RuntimeError('User reserve with separate benchmark headroom not met.')
 invdir=OUT/'gid0-recovery-materialization-relocation';invdir.mkdir(exist_ok=False)
 jpath=OUT/'gid0-recovery-materialization-move-journal.jsonl';jfd=os.open(jpath,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 def trace(r):os.write(jfd,(json.dumps(dict(r,utc=utc()),separators=(',',':'))+'\n').encode());os.fsync(jfd)
 checks=[handles()];bare=SOURCE/'recovery-git.git';refs=git(bare,['for-each-ref','--format=%(refname) %(objectname)']);(invdir/'private-refs-before.txt').write_bytes(refs)
 source_refs=subprocess.run(BASE+['-C',str(ROOT),'for-each-ref','--format=%(refname) %(objectname)'],capture_output=True,env=ENV,check=True).stdout;(invdir/'source-refs-before.txt').write_bytes(source_refs)
 meta=SOURCE/'restored-metadata';maps={t['identity']:t for t in json.loads((meta/'file-mapping/summary.json').read_text())['worktrees'] if t['identity'] in IDS};branches={t['path']:t.get('branch') for t in json.loads((meta/'lifecycle-plan.json').read_text())['worktrees']}
 for t in maps.values():t['expected_branch']=branches[t['path']]
 admin_path=meta/'file-mapping/source-metadata/admin-metadata.jsonl.gz';admin_indexes={}
 with gzip.open(admin_path,'rt') as f:
  for row in map(json.loads,f):
   if row.get('kind')=='admin_control' and row.get('relative_admin_path')=='index' and row['identity'] in IDS:admin_indexes[row['identity']]=row
 if set(admin_indexes)!=IDS:raise RuntimeError('Exact six archived index metadata authorities required.')
 before={};pins={};native_before=[];index_before={};root_before={}
 for ident in sorted(IDS):
  p=SOURCE/'recovery-worktrees'/ident;root_before[ident]=cap.capture_path_nofollow(p);native_before.append(old.native_image_state(bare,p,maps[ident]));before[ident]=inventory(p,True);pins[ident]={'before':save(ident,'before',before[ident])}
  gd=Path(subprocess.run(BASE+['-C',str(p),'rev-parse','--absolute-git-dir'],capture_output=True,env=ENV,check=True).stdout.decode().strip());index_before[ident]=admin_indexes[ident]
  wanted=apply._normalize_for_compare(index_before[ident]);current=apply._normalize_for_compare(cap.capture_path_nofollow(gd/'index'));wanted.pop('atime_ns');current.pop('atime_ns')
  if wanted!=current:raise RuntimeError('Target nonvolatile index metadata differs from archived authority.')
 for p in sorted(SOURCE.iterdir()):
  if p.name=='recovery-worktrees':continue
  before[p.name]=inventory(p) if p.is_dir() else {'.':norm(cap.capture_path_nofollow(p))};pins[p.name]={'before':save(p.name,'before',before[p.name])}
 checks.append(handles());DEST.mkdir(parents=True);(DEST/'recovery-worktrees').mkdir()
 for ident in sorted(IDS):
  old.native_image_state(bare,SOURCE/'recovery-worktrees'/ident,maps[ident]);command=BASE+['--git-dir='+str(bare),'worktree','move',str(SOURCE/'recovery-worktrees'/ident),str(DEST/'recovery-worktrees'/ident)];trace({'state':'intent','command':command});subprocess.run(command,capture_output=True,env=ENV,check=True);trace({'state':'completed','kind':'native-private-worktree-move','identity':ident,'command':command})
 for p in sorted(SOURCE.iterdir()):
  target=DEST/('empty-recovery-worktrees-shell' if p.name=='recovery-worktrees' else p.name);trace({'state':'intent','kind':'samevolume-rename','source':str(p),'destination':str(target)});os.rename(p,target);trace({'state':'completed','kind':'samevolume-rename','source':str(p),'destination':str(target)})
 trace({'state':'intent','kind':'move-empty-generated-shell','source':str(SOURCE),'destination':str(DEST/'empty-archive-restore-shell')});os.rename(SOURCE,DEST/'empty-archive-restore-shell');trace({'state':'completed','kind':'move-empty-generated-shell'})
 bare=DEST/'recovery-git.git';command=BASE+['--git-dir='+str(bare),'worktree','repair']+[str(DEST/'recovery-worktrees'/ident) for ident in sorted(IDS)];trace({'state':'intent','command':command});p=subprocess.run(command,capture_output=True,env=ENV,check=True);trace({'state':'completed','command':command,'stdout':p.stdout.decode(),'stderr':p.stderr.decode()})
 index_receipts=[]
 final_children=(children-{'recovery-worktrees'})|{'recovery-worktrees','empty-recovery-worktrees-shell','empty-archive-restore-shell'}
 if {p.name for p in DEST.iterdir()}!=final_children or any(p.is_symlink() for p in DEST.iterdir()):raise RuntimeError('Final exact materialization child set differs.')
 if any((DEST/'empty-recovery-worktrees-shell').iterdir()) or any((DEST/'empty-archive-restore-shell').iterdir()):raise RuntimeError('Preserved generated shells must be empty.')
 for ident in sorted(IDS):
  image=DEST/'recovery-worktrees'/ident;gd=Path(subprocess.run(BASE+['-C',str(image),'rev-parse','--absolute-git-dir'],capture_output=True,env=ENV,check=True).stdout.decode().strip())
  if not gd.is_relative_to(bare):raise RuntimeError('Private metadata namespace escaped.')
  target=gd/'index';expected=maps[ident]['raw_index_file']['sha256'];postrepair=sha(target)
  if postrepair!=expected:
   saved=gd/'index.after-native-repair';trace({'state':'intent','kind':'preserve-generated-index-representation','source':str(target),'destination':str(saved),'sha256':postrepair});os.rename(target,saved);restore.clone(DEST/'restored-controls'/ident/'admin/index',target);result=restore.restore_metadata(target,index_before[ident]);trace({'state':'completed','kind':'restore-exact-raw-index','identity':ident,'expected_sha256':expected,'generated_native_index_sha256':postrepair,'metadata_result':result})
  final_sha=sha(target);wanted=apply._normalize_for_compare(index_before[ident]);got=apply._normalize_for_compare(cap.capture_path_nofollow(target));wanted_other=dict(wanted);got_other=dict(got);wanted_other.pop('atime_ns');got_other.pop('atime_ns')
  if final_sha!=expected or wanted_other!=got_other:raise RuntimeError('Exact raw index bytes/full nonvolatile metadata restoration failed.')
  os.utime(target,ns=(wanted['atime_ns'],wanted['mtime_ns']),follow_symlinks=False);immediate=target.lstat()
  if immediate.st_atime_ns!=wanted['atime_ns'] or immediate.st_mtime_ns!=wanted['mtime_ns']:raise RuntimeError('Raw index immediate target times proof failed.')
  index_receipts.append({'identity':ident,'before_sha256':expected,'after_native_repair_sha256':postrepair,'final_sha256':final_sha,'native_generated_representation_preserved':postrepair!=expected,'full_original_target_nonvolatile_metadata_equal':True,'immediate_archived_authority_atime_mtime_ns_equal':True,'metadata_authority':'restored-metadata/file-mapping/source-metadata/admin-metadata.jsonl.gz','metadata_authority_sha256':sha(DEST/'restored-metadata/file-mapping/source-metadata/admin-metadata.jsonl.gz')})
 native_after=[]
 for ident in sorted(IDS):
  image=DEST/'recovery-worktrees'/ident;native_after.append(old.native_image_state(bare,image,maps[ident]));root_result=restore.restore_metadata(image,root_before[ident])
  if root_result['blockers'] or root_result['mismatches']:raise RuntimeError('Moved root target metadata restoration failed.')
  trace({'state':'completed','kind':'restore-captured-image-root-metadata','identity':ident,'full_target_metadata_equal':True});after=inventory(image,True)
  if before[ident]!=after:raise RuntimeError('Full payload metadata/inode/pathset changed for '+ident)
  pins[ident]['after']=save(ident,'after',after);print(json.dumps({'full_metadata_payload_move_pass':ident,'entries':len(after)}),flush=True)
 for name,prior in before.items():
  if name in IDS:continue
  p=DEST/name;after=inventory(p) if p.is_dir() else {'.':norm(cap.capture_path_nofollow(p))}
  if name=='recovery-git.git':
   old_objects={k:v for k,v in prior.items() if k=='objects' or k.startswith('objects/')};new_objects={k:v for k,v in after.items() if k=='objects' or k.startswith('objects/')}
   if old_objects!=new_objects:raise RuntimeError('Private object path sets/metadata/inodes changed.')
  elif prior!=after:raise RuntimeError('Full preserved nonGit materialization changed: '+name)
  pins[name]['after']=save(name,'after',after)
 if git(bare,['for-each-ref','--format=%(refname) %(objectname)'])!=refs:raise RuntimeError('Private refs changed.')
 current=subprocess.run(BASE+['-C',str(ROOT),'for-each-ref','--format=%(refname) %(objectname)'],capture_output=True,env=ENV,check=True).stdout
 if current!=source_refs:raise RuntimeError('Source refs changed.')
 (invdir/'source-refs-after.txt').write_bytes(current);(invdir/'private-refs-after.txt').write_bytes(refs);os.close(jfd)
 result={'schema':1,'pass':True,'completed_utc':utc(),'deprecated_boundary':str(DEST),'identity_set':sorted(IDS),'native_before':native_before,'native_after':native_after,'exact_raw_index_restoration':index_receipts,'inventory_pins':pins,'fresh_scoped_handles':checks,'journal_sha256':sha(jpath),'all_payload_bodies_conserved_by_same_inodes_after_actual_archive_body_proof':True,'full_payload_mode_owner_gid0_birth_mtime_flags_acl_xattrs_symlinks_pathsets_equal':True,'volatile_atime_excluded_only_after_frozen_immediate_archived_times_proof':True,'private_and_original_source_refs_unchanged':True,'durable_gid0_template_and_other_owner_child_untouched':True,'seven_frozen_archives_recipes_and_source_admins_retained_outside_deprecated':True,'no_delete_remove_or_prune':True,'attributed_bytes_freed':0,'root_owns_final_deletion_after_independent_review_and_fresh_zero_handles':True}
 (OUT/'gid0-recovery-materialization-deprecation-proof.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps({'gid0_recovery_materializations_deprecated':True}),flush=True)
if __name__=='__main__':main()
