#!/usr/bin/env python3
"""Authorized supported moves only; preserve payloads, original indexes/branches/admin identities."""
import datetime,gzip,hashlib,json,os,stat,subprocess,sys
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle'
ARC=ROOT/'data/archives/worktree-conservation-20261014'
META=ARC/'gid0-ownership-template/archive-only-six-recovery-20261014/restored-metadata'
sys.path.insert(0,str(META/'file-mapping/source-metadata'))
import capture_source_metadata as cap
import apply_source_metadata as apply
ENV=dict(os.environ,GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL='/dev/null',GIT_OPTIONAL_LOCKS='0',GIT_NO_REPLACE_OBJECTS='1',GIT_NO_LAZY_FETCH='1')
for k in ['GIT_DIR','GIT_COMMON_DIR','GIT_OBJECT_DIRECTORY','GIT_ALTERNATE_OBJECT_DIRECTORIES','GIT_INDEX_FILE','GIT_WORK_TREE']:ENV.pop(k,None)
BASE=['/usr/bin/git','--no-optional-locks','-c','core.hooksPath=/dev/null','-c','gc.auto=0','-c','maintenance.auto=false','-c','core.fsmonitor=false','-c','core.untrackedCache=false']
def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def digest(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
def git(path,args):return subprocess.run(BASE+['-C',str(path)]+args,capture_output=True,env=ENV,check=True).stdout
def handles(path):
 p=subprocess.run(['/usr/sbin/lsof','-nP','-Fpcn','+D',str(path)],capture_output=True,text=True)
 r={'checked_utc':utc(),'path':str(path),'exit_code':p.returncode,'stdout':p.stdout,'stderr':p.stderr}
 if p.returncode!=1 or p.stdout or p.stderr:raise RuntimeError('Non-quiescent or failed targeted handle check: '+str(path))
 return r
COMMANDS={'status':['status','--porcelain=v1','-z','--untracked-files=all'],'index':['ls-files','--stage','-z'],'flags':['ls-files','-v','-z'],'untracked':['ls-files','--others','--exclude-standard','-z'],'ignored':['ls-files','--others','--ignored','--exclude-standard','-z']}
def native(path,tree):
 head=git(path,['rev-parse','HEAD']).decode().strip();b=subprocess.run(BASE+['-C',str(path),'symbolic-ref','-q','HEAD'],capture_output=True,env=ENV).stdout.decode().strip() or None
 checks={k:hashlib.sha256(git(path,v)).hexdigest() for k,v in COMMANDS.items()}
 admin=Path(git(path,['rev-parse','--absolute-git-dir']).decode().strip())
 index=digest(admin/'index')
 if head!=tree['HEAD'] or index!=tree['raw_index_file']['sha256'] or any(checks[k]!=tree['current_git_command_sha256'][k] for k in checks):raise RuntimeError('Fresh source Git state diverged: '+str(path))
 return {'head':head,'branch':b,'admin':str(admin),'index_sha256':index,'command_sha256':checks}
def norm(row):
 v=apply._normalize_for_compare(row);v.pop('atime_ns',None);return v

def main():
 plan=json.loads((OUT/'historical-source-deprecation-plan.json').read_text())
 maps={t['identity']:t for t in json.loads((META/'file-mapping/summary.json').read_text())['worktrees']}
 ms={t['identity']:t for t in json.loads((META/'file-mapping/source-metadata/summary.json').read_text())['trees']}
 review=json.loads((OUT/'recovery-image-review/gid0-six-review/summary.json').read_text())
 if not review.get('pass'):raise RuntimeError('Fullindependent6GID0proofPASSrequired.')
 passed={a['identity'] for a in plan['actions']}
 if plan['count']!=6 or len(plan['actions'])!=6:raise RuntimeError('Exact6 plan required.')
 report=OUT/'historical-source-relocation';report.mkdir(exist_ok=True);results=[]
 refs_before=git(ROOT,['for-each-ref','--format=%(refname) %(objectname)']);(report/'refs-before.txt').write_bytes(refs_before)
 startfree=os.statvfs(ROOT).f_bavail*os.statvfs(ROOT).f_frsize
 for action in plan['actions']:
  ident=action['identity'];source=Path(action['source']);dest=Path(action['destination']);tree=maps[ident]
  if (report/(ident+'-receipt.json')).exists():raise RuntimeError('Existing historical-source move receipt requires explicit fresh reconciliation; failclosed ratherthan silentlyreuse.')
  if ident not in passed or str(source) not in {a['source'] for a in plan['actions']} or dest.parent!=ROOT/'__deprecated/storage-consolidation-20261014/historical-registered-worktrees' or dest.name!=source.name or not source.is_dir() or source.is_symlink() or dest.exists():raise RuntimeError('Plan/source/destination conservation guard failed.')
  hp=handles(source);before_native=native(source,tree)
  if tree['path']!=str(source) or Path(before_native['admin']).parent!=ROOT/'.git/worktrees' or before_native['branch']!=action['branch'] or Path(before_native['admin']).name!=action['admin_id']:raise RuntimeError('Branch/admin identity guard failed.')
  hashes={}
  with gzip.open(META/'file-mapping/source-hashes'/f'{ident}-source-hashes.jsonl.gz','rt') as f:
   for r in map(json.loads,f):hashes[r['path']]=r
  with gzip.open(META/'file-mapping/source-metadata'/ms[ident]['file'],'rt') as f:rows=list(map(json.loads,f))
  snapshots={};before_file=report/(ident+'-before.jsonl.gz')
  with gzip.open(before_file,'xt',compresslevel=6) as manifest:
   for row in rows:
    rel=row['path'];p=source if rel=='.' else source/rel
    if row['type']=='absent_source_path':
     if p.exists() or p.is_symlink():raise RuntimeError('Archived absent path became present.')
     continue
    c=cap.capture_path_nofollow(p)
    if rel!='.git' and norm(c)!=norm(row):raise RuntimeError('Source metadata no longer matches conserved record: '+str(p))
    h=None
    if row['type']=='regular_file' and rel!='.git':
     h=digest(p)
     if h!=hashes[rel]['raw_sha256']:raise RuntimeError('Source body no longer matches conserved record: '+str(p))
    if row['type']=='symlink' and c['symlink_target']!=row['symlink_target']:raise RuntimeError('Source symlink differs.')
    snapshots[rel]=c;manifest.write(json.dumps({'path':rel,'sha256':h,'metadata':c},separators=(',',':'))+'\n')
  hp2=handles(source)
  if native(source,tree)!=before_native:raise RuntimeError('Native state changed immediately before supported move.')
  dest.parent.mkdir(parents=True,exist_ok=True)
  command=BASE+['-C',str(ROOT),'worktree','move',str(source),str(dest)]
  started=utc();moved=subprocess.run(command,capture_output=True,env=ENV)
  if moved.returncode:raise RuntimeError('Supported move failed: '+moved.stderr.decode())
  after_native=native(dest,tree)
  admin=Path(after_native['admin']);reverse_pointer=(admin/'gitdir').read_text().strip()
  if reverse_pointer!=str(dest/'.git') or git(dest,['rev-parse','--show-toplevel']).decode().strip()!=str(dest):raise RuntimeError('Native registration reverse-pointer validation failed.')
  if after_native!=before_native:raise RuntimeError('Supported move changed Git identities/index/state unexpectedly.')
  after_file=report/(ident+'-after.jsonl.gz');checked=0
  with gzip.open(after_file,'xt',compresslevel=6) as manifest:
   for row in rows:
    rel=row['path'];p=dest if rel=='.' else dest/rel
    if row['type']=='absent_source_path':
     if p.exists() or p.is_symlink():raise RuntimeError('Absent path became present after move.')
     continue
    c=cap.capture_path_nofollow(p);old=snapshots[rel];after_hash=None
    if rel!='.git':
     if norm(c)!=norm(old) or c['lstat_after']['inode']!=old['lstat_after']['inode'] or c['lstat_after']['device']!=old['lstat_after']['device']:raise RuntimeError('Move changed payload metadata/inode: '+str(p))
     if row['type']=='regular_file':
      after_hash=digest(p)
      if after_hash!=hashes[rel]['raw_sha256']:raise RuntimeError('Moved body hash differs.')
     if row['type']=='symlink' and c['symlink_target']!=old['symlink_target']:raise RuntimeError('Moved symlink differs.')
    checked+=1;manifest.write(json.dumps({'path':rel,'sha256':after_hash,'metadata':c,'historical_atime_conserved_in_archive':True},separators=(',',':'))+'\n')
  r={'schema':1,'pass':True,'identity':ident,'started_utc':started,'completed_utc':utc(),'source':str(source),'destination':str(dest),'native_supported_command':command,'exit_code':0,'native_before':before_native,'native_after':after_native,'fresh_scoped_handles':[hp,hp2],'payload_metadata_and_inodes_equal':True,'all_regular_payload_hashes_equal':True,'symlinks_absences_equal':True,'metadata_entries_checked':checked,'original_dot_git_preserved_in_archive':True,'dot_git_and_admin_gitdir_pointers_updated_by_native_git':True,'branches_refs_and_admin_namespace_preserved':True,'native_reverse_gitdir_pointer':reverse_pointer,'volatile_atime_excluded_from_post_reader_equality_historical_values_preserved':True,'before_manifest_sha256':digest(before_file),'after_manifest_sha256':digest(after_file),'logical_bytes':action['logical_bytes'],'move_attributed_bytes_freed':0,'no_remove_prune_or_direct_delete':True}
  (report/(ident+'-receipt.json')).write_text(json.dumps(r,indent=2)+'\n');results.append(r);print(json.dumps({'moved':ident,'logical_bytes':r['logical_bytes'],'completed':len(results)}),flush=True)
 refs_after=git(ROOT,['for-each-ref','--format=%(refname) %(objectname)']);(report/'refs-after.txt').write_bytes(refs_after)
 if refs_before!=refs_after:raise RuntimeError('Ref map changed during supported relocation.')
 r={'schema':1,'pass':True,'completed_utc':utc(),'worktrees':results,'count':len(results),'logical_bytes_moved':sum(x['logical_bytes'] for x in results),'attributed_bytes_freed':0,'refs_before_after_equal':True,'start_free_bytes_observed':startfree,'end_free_bytes_observed':os.statvfs(ROOT).f_bavail*os.statvfs(ROOT).f_frsize,'other_project_space_fluctuations_possible':True,'root_owns_any_final_deprecated_deletion':True}
 (OUT/'historical-source-relocation-proof.json').write_text(json.dumps(r,indent=2)+'\n')
if __name__=='__main__':main()
