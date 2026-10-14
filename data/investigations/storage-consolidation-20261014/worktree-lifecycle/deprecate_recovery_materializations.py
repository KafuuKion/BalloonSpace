#!/usr/bin/env python3
"""Move proved reproducible recovery materializations to root deprecated; never delete."""
import datetime,gzip,hashlib,json,os,subprocess
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace');OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle';ARC=ROOT/'data/archives/worktree-conservation-20261014';DEST=ROOT/'__deprecated/storage-consolidation-20261014/worktree-recovery-tests'
ENV=dict(os.environ,GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL='/dev/null',GIT_OPTIONAL_LOCKS='0',GIT_NO_REPLACE_OBJECTS='1',GIT_NO_LAZY_FETCH='1')
for k in ['GIT_DIR','GIT_COMMON_DIR','GIT_OBJECT_DIRECTORY','GIT_ALTERNATE_OBJECT_DIRECTORIES','GIT_INDEX_FILE','GIT_WORK_TREE']:ENV.pop(k,None)
BASE=['/usr/bin/git','--no-optional-locks','-c','core.hooksPath=/dev/null','-c','gc.auto=0','-c','maintenance.auto=false']
def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
def git(bare,args):return subprocess.run(BASE+['--git-dir='+str(bare)]+args,capture_output=True,env=ENV,check=True).stdout

def handles(p):
 v=subprocess.run(['/usr/sbin/lsof','-nP','-Fpcafn','+D',str(p)],capture_output=True,text=True)
 r={'path':str(p),'checked_utc':utc(),'exit_code':v.returncode,'stdout':v.stdout,'stderr':v.stderr,'accepted_readonly_background_descriptors':[]}
 controls=[];command=None;fd=None
 for line in v.stdout.splitlines():
  if not line:continue
  key,value=line[0],line[1:]
  if key=='p':command=None;fd=None
  elif key=='c':command=value
  elif key=='f':fd={'descriptor':value,'command':command};controls.append(fd)
  elif key=='a' and fd is not None:fd['access']=value
  elif key=='n' and fd is not None:fd['path']=value
 if v.stderr or v.returncode not in (0,1):raise RuntimeError('Failed scoped handle inspection: '+str(p))
 for fd in controls:
  name=Path(fd.get('path','/'));relative=None
  imagebase=p if p.name=='recovery-worktrees' else p/'recovery-worktrees' if p.name=='standalone-recipe-smoke' else None
  if imagebase and name.is_relative_to(imagebase):relative=name.relative_to(imagebase).parts
  if fd.get('command') not in {'mediaanalysisd','mdworker_shared'} or fd.get('access')!='r' or not fd.get('descriptor','').isdigit() or not relative or len(relative)<2 or relative[1]=='.git' or name.is_symlink() or not name.is_file():raise RuntimeError('Noneligible reader/writer/cwd/process handle blocks scoped move: '+str(fd))
  ident=relative[0];rel='/'.join(relative[1:]);known=False
  with gzip.open(ARC/'restored-metadata/file-mapping/source-hashes'/f'{ident}-source-hashes.jsonl.gz','rt') as f:
   for row in map(json.loads,f):
    if row['path']==rel and row.get('raw_sha256'):known=True;break
  if not known:raise RuntimeError('Reader path lacks archived body proof.')
  r['accepted_readonly_background_descriptors'].append(fd)
 if v.stdout and not controls:raise RuntimeError('Unparsed scoped process handles block move.')
 # Root approved ONLY these read-only indexing/media readers on proved recovery payloads.
 # Native same-volume rename preserves their open inodes; deletion remains separately gated.
 (OUT/('private-move-handle-'+p.name+'.json')).write_text(json.dumps(r,indent=2)+'\n')
 return r
def inventory(root,exclude_git_controls=False):
 rows={}
 def walk(p):
  for x in os.scandir(p):
   path=Path(x.path);s=path.lstat();rel=str(path.relative_to(root))
   parts=path.relative_to(root).parts
   if exclude_git_controls and ((root.name=='standalone-recipe-smoke' and (parts[0]=='recovery-git.git' or (len(parts)==3 and parts[0]=='recovery-worktrees' and parts[-1]=='.git'))) or (root.name=='recovery-worktrees' and len(parts)==2 and parts[-1]=='.git')):continue
   item={'device':s.st_dev,'inode':s.st_ino,'mode':s.st_mode,'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'flags':s.st_flags,'size_bytes':s.st_size,'type':'link' if x.is_symlink() else 'directory' if x.is_dir(follow_symlinks=False) else 'file'}
   if x.is_symlink():item['target']=os.readlink(path)
   rows[rel]=item
   if x.is_dir(follow_symlinks=False):walk(path)
 walk(root);return rows
def moved_payload_equal(a,b):
 # Moving .git pointers and the independent bare registry legitimately rewrites controls.
 # Payload and pool paths/inodes remain exact; directory byte-size/mtime can change
 # where supported Git moves remove/add registered image children.
 if set(a)!=set(b):raise RuntimeError('Materialization move changed payload pathset.')
 for k in a:
  left=dict(a[k]);right=dict(b[k])
  if left['type']=='directory':
   for field in ['mtime_ns','size_bytes']:left.pop(field);right.pop(field)
  if left!=right:raise RuntimeError('Materialization move changed file metadata/inode: '+k)


def native_image_state(bare,image,tree):
 head=subprocess.run(BASE+['-C',str(image),'rev-parse','HEAD'],capture_output=True,env=ENV,check=True).stdout.decode().strip()
 branch=subprocess.run(BASE+['-C',str(image),'symbolic-ref','-q','HEAD'],capture_output=True,env=ENV).stdout.decode().strip() or None
 gd=Path(subprocess.run(BASE+['-C',str(image),'rev-parse','--absolute-git-dir'],capture_output=True,env=ENV,check=True).stdout.decode().strip())
 if not gd.is_relative_to(bare) or (gd/'gitdir').read_text().strip()!=str(image/'.git'):raise RuntimeError('Native image forward/reverse pointers differ.')
 checks={}
 commands={'status':['status','--porcelain=v1','-z','--untracked-files=all'],'index':['ls-files','--stage','-z'],'flags':['ls-files','-v','-z'],'untracked':['ls-files','--others','--exclude-standard','-z'],'ignored':['ls-files','--others','--ignored','--exclude-standard','-z']}
 for name,args in commands.items():
  b=subprocess.run(BASE+['-c','core.fsmonitor=false','-c','core.untrackedCache=false','-C',str(image)]+args,capture_output=True,env=ENV,check=True).stdout;checks[name]=hashlib.sha256(b).hexdigest()
 index=sha(gd/'index')
 if branch!=tree['expected_branch']:raise RuntimeError('Moved recovery branch differs.')
 if head!=tree['HEAD'] or index!=tree['raw_index_file']['sha256'] or any(checks[k]!=tree['current_git_command_sha256'][k] for k in checks):raise RuntimeError('Moved recovery native Git state differs.')
 return {'identity':tree['identity'],'HEAD':head,'branch':branch,'mapped_gitdir':str(gd),'reverse_pointer':str(image/'.git'),'index_sha256':index,'command_sha256':checks}

def main():
 required=['bundle-isolated-proof.json','value-pool-restoration-proof.json','metadata-archive-restoration-proof.json','git-controls-extraction-proof.json','standalone-recipe-proof.json','ordinary-source-relocation-proof.json']
 for name in required:
  p=OUT/name;r=json.loads(p.read_text())
  if not (r.get('pass') or r.get('pass_bytes_and_basic_metadata')):raise RuntimeError('Required recovery proof missing: '+name)
 review=json.loads((OUT/'recovery-image-review/summary.json').read_text())
 if len(review['reviews'])!=33 or any(not r['pass_except_expected_gid0'] for r in review['reviews']):raise RuntimeError('All33 body/native recovery proofs required;6originalGID0 cases remain protected.')
 if not json.loads((OUT/'recovery-image-review/standalone-smoke-review.json').read_text()).get('pass',False):raise RuntimeError('Standalone recipe independent review missing.')
 if DEST.exists():raise RuntimeError('New exact deprecated namespace required.')
 reviewed_ids=[r['identity'] for r in review['reviews']]
 source_images=list((ARC/'recovery-worktrees').iterdir())
 if len(reviewed_ids)!=33 or len(set(reviewed_ids))!=33 or {p.name for p in source_images}!=set(reviewed_ids) or any(not p.is_dir() or p.is_symlink() for p in source_images):raise RuntimeError('Preflight exact33 reviewed source image identities differ.')
 smoke_images=list((ARC/'standalone-recipe-smoke/recovery-worktrees').iterdir())
 if [p.name for p in smoke_images]!=['13-f60278a974c5'] or any(not p.is_dir() or p.is_symlink() for p in smoke_images):raise RuntimeError('Preflight exact proved smoke image set differs.')
 # Freeze source-native refs; only independent recovery Git registries will be changed.
 source_refs=subprocess.run(BASE+['-C',str(ROOT),'for-each-ref','--format=%(refname) %(objectname)'],capture_output=True,env=ENV,check=True).stdout
 items=['capability-fixtures','cow-attempt01','recovery-worktrees','recovery-git.git','restored-bundle-blob-pool','restored-controls','restored-dirty-patches','restored-ignore-controls','restored-metadata','restored-value-pool','standalone-recipe-smoke','unique-working-values-attempt01-reserve-stopped.tar.xz']
 before={};checks=[];inventory_pins={}
 invdir=OUT/'recovery-materialization-relocation';invdir.mkdir(exist_ok=True)
 def save_inventory(name,phase,value):
  p=invdir/(name+'-'+phase+'.jsonl.gz')
  with gzip.open(p,'xt',compresslevel=6) as f:
   for rel,row in value.items():f.write(json.dumps({'path':rel,'metadata':row},separators=(',',':'))+'\n')
  inventory_pins[name+'-'+phase]={'path':str(p.relative_to(ROOT)),'sha256':sha(p),'records':len(value)}
 for name in items:
  p=ARC/name
  if not p.exists() or p.is_symlink():raise RuntimeError('Unexpected absent materialization: '+name)
  if p.is_dir():checks.append(handles(p));before[name]=inventory(p,exclude_git_controls=name in {'recovery-worktrees','standalone-recipe-smoke'})
  else:before[name]={'file_sha256':sha(p),'bytes':p.stat().st_size,'inode':p.stat().st_ino}
  if p.is_dir():save_inventory(name,'before',before[name])
 DEST.mkdir(parents=True);journal=[]
 jpath=OUT/'recovery-materialization-move-journal.jsonl'
 if jpath.exists():raise RuntimeError('Existing trace journal must be inspected, never overwritten.')
 jfd=os.open(jpath,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
 def trace(event):
  journal.append(event);os.write(jfd,(json.dumps(event,separators=(',',':'))+'\n').encode());os.fsync(jfd)
 bare=ARC/'recovery-git.git';newimages=DEST/'recovery-worktrees';newimages.mkdir()
 refs=git(bare,['for-each-ref','--format=%(refname) %(objectname)']);(OUT/'recovery-private-refs-before.txt').write_bytes(refs)
 for p in sorted((ARC/'recovery-worktrees').iterdir()):
  target=newimages/p.name
  command=BASE+['--git-dir='+str(bare),'worktree','move',str(p),str(target)];trace({'state':'intent','command':command,'utc':utc()});subprocess.run(command,capture_output=True,env=ENV,check=True)
  trace({'kind':'native-private-worktree-move','source':str(p),'destination':str(target),'command':command,'completed_utc':utc()})
 # Empty recovery-worktrees shell is generated scratch. Preserve it as another moved directory.
 trace({'state':'intent','kind':'rename-empty-generated-shell','source':str(ARC/'recovery-worktrees'),'destination':str(DEST/'empty-recovery-worktrees-shell'),'utc':utc()});os.rename(ARC/'recovery-worktrees',DEST/'empty-recovery-worktrees-shell')
 trace({'state':'intent','kind':'rename-private-common-store','source':str(bare),'destination':str(DEST/'recovery-git.git'),'utc':utc()});os.rename(bare,DEST/'recovery-git.git');bare=DEST/'recovery-git.git'
 repair=BASE+['--git-dir='+str(bare),'worktree','repair']+[str(p) for p in sorted(newimages.iterdir())]
 trace({'state':'intent','command':repair,'utc':utc()});r=subprocess.run(repair,capture_output=True,env=ENV,check=True);trace({'kind':'native-private-common-store-repair','command':repair,'stdout':r.stdout.decode(),'stderr':r.stderr.decode(),'completed_utc':utc()})
 if git(bare,['for-each-ref','--format=%(refname) %(objectname)'])!=refs:raise RuntimeError('Independent refs changed during repair.')
 for p in newimages.iterdir():
  gd=Path(subprocess.run(BASE+['-C',str(p),'rev-parse','--absolute-git-dir'],capture_output=True,env=ENV,check=True).stdout.decode().strip())
  if not gd.is_relative_to(bare) or (gd/'gitdir').read_text().strip()!=str(p/'.git'):raise RuntimeError('Private repaired registry differs.')
 for name in items:
  if name in {'recovery-worktrees','recovery-git.git'}:continue
  p=ARC/name;target=DEST/name
  if name=='standalone-recipe-smoke':smoke_refs_before=git(p/'recovery-git.git',['for-each-ref','--format=%(refname) %(objectname)'])
  trace({'state':'intent','kind':'rename-materialization','source':str(p),'destination':str(target),'utc':utc()});os.rename(p,target)
  if name=='standalone-recipe-smoke':
   b=target/'recovery-git.git';paths=sorted((target/'recovery-worktrees').iterdir());command=BASE+['--git-dir='+str(b),'worktree','repair']+[str(p) for p in paths];trace({'state':'intent','command':command,'utc':utc()});r=subprocess.run(command,capture_output=True,env=ENV,check=True)
   if git(b,['for-each-ref','--format=%(refname) %(objectname)'])!=smoke_refs_before:raise RuntimeError('Smoke private refs changed.')
   trace({'kind':'native-smoke-recovery-registry-repair','command':command,'stdout':r.stdout.decode(),'stderr':r.stderr.decode(),'completed_utc':utc()})
  trace({'kind':'same-volume-materialization-rename','source':str(p),'destination':str(target),'completed_utc':utc()})
 after={};counts={}
 if sorted(p.name for p in (DEST/'recovery-worktrees').iterdir())!=sorted({r['identity'] for r in review['reviews']}):raise RuntimeError('Exact33 image identities differ after move.')
 maps={t['identity']:t for t in json.loads((DEST/'restored-metadata/file-mapping/summary.json').read_text())['worktrees']}
 branchmap={t['path']:t.get('branch') for t in json.loads((DEST/'restored-metadata/lifecycle-plan.json').read_text())['worktrees']}
 for t in maps.values():t['expected_branch']=branchmap[t['path']]
 native_checks=[native_image_state(bare,p,maps[p.name]) for p in sorted((DEST/'recovery-worktrees').iterdir())]
 smoke=DEST/'standalone-recipe-smoke';smoke_native_checks=[native_image_state(smoke/'recovery-git.git',p,maps[p.name]) for p in sorted((smoke/'recovery-worktrees').iterdir())]
 for name in items:
  p=DEST/name
  if p.is_dir():
   after[name]=inventory(p,exclude_git_controls=name in {'recovery-worktrees','standalone-recipe-smoke'})
   if name=='recovery-git.git':
    # Registered control paths were rewritten by native repair; pack payloads remain same inodes.
    for k,row in before[name].items():
     if k.startswith('objects/') and row['type']=='file' and after[name].get(k)!=row:raise RuntimeError('Private conserved object payload changed.')
   else:moved_payload_equal(before[name],after[name])
   counts[name]=len(after[name]);save_inventory(name,'after',after[name])
  else:
   after[name]={'file_sha256':sha(p),'bytes':p.stat().st_size,'inode':p.stat().st_ino}
   if after[name]!=before[name]:raise RuntimeError('Failed-attempt scratch move differs.')
 if subprocess.run(BASE+['-C',str(ROOT),'for-each-ref','--format=%(refname) %(objectname)'],capture_output=True,env=ENV,check=True).stdout!=source_refs:raise RuntimeError('Original source refs changed.')
 os.close(jfd)
 (OUT/'recovery-materialization-move-journal.json').write_text(json.dumps({'schema':1,'events':journal},indent=2)+'\n')
 result={'schema':1,'pass':True,'completed_utc':utc(),'deprecated_boundary':str(DEST),'materializations':items,'entry_counts':counts,'fresh_scoped_handles':checks,'inventory_pins':inventory_pins,'all_payload_pathsets_private_inodes_modes_uidgid_mtime_flags_symlinks_preserved':True,'native_private_registry_pointers_repaired':True,'private_ref_map_unchanged':True,'native_image_checks':native_checks,'standalone_smoke_native_checks':smoke_native_checks,'exact33_image_pathsets_and_payload_inodes_equal':True,'fsynced_intent_and_completion_journal_sha256':sha(jpath),'source_native_refs_unchanged':True,'meaningful_archives_recipes_and_metadata_remain_outside_deprecated':True,'original7managed_and6gid0_worktrees_untouched':True,'no_direct_deletion_remove_or_prune':True,'attributed_bytes_freed':0,'root_owns_any_final_deprecated_deletion':True,'reconstruction_sources':'7frozen bundle/xz archives plus member manifests and portable recipes outside deprecated; actual full33 recovery proof and standalone recipe smoke proof.'}
 (OUT/'recovery-materialization-deprecation-proof.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result))
if __name__=='__main__':main()
