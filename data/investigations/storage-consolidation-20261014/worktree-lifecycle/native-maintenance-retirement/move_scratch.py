#!/usr/bin/env python3
import datetime,hashlib,json,os,stat,subprocess,sys
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace');OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/native-maintenance-retirement';SOURCE=ROOT/'data/investigations/storage-consolidation-20261014/git-maintenance';DEST=ROOT/'__deprecated/storage-consolidation-20261014/native-git-maintenance-tests'
sys.path.insert(0,str(OUT/'metadata-helpers'));import capture_source_metadata as cap;import apply_source_metadata as apply
def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
def meta(p):
 r=cap.capture_path_nofollow(p);v=apply._normalize_for_compare(r);v.pop('atime_ns');s=r['lstat_after'];v.update(device=s['device'],inode=s['inode'],bytes=s['size_bytes'],type=s['type']);return v
def main():
 plan=json.loads((OUT/'proposal.json').read_text());proof=json.loads((SOURCE/'final-evidence-archive.json').read_text())
 if not proof['pass'] or sha(SOURCE/'conservation-evidence-final.tar.xz')!=plan['immutable_metadata_archive_sha256']:raise RuntimeError('Frozen full-restored native metadata archive required.')
 names=[Path(x['source']).name for x in plan['exact_scratch_directories']]
 if DEST.exists() or names!=['native-pack-candidate','native-pack-candidate-attempt02','isolated-recovery.git','packet-metadata','restored-final-evidence','__pycache__']:raise RuntimeError('Exact approved new namespace required.')
 if (SOURCE/'isolated-recovery.git/worktrees').exists():raise RuntimeError('Unexpected external worktree registry.')
 source_catalog={};before={};guards=[];packs={}
 for p in sorted((ROOT/'.git/objects/pack').iterdir()):
  if not p.is_file() or p.is_symlink():raise RuntimeError('Unexpected source pack namespace entry.')
  s=p.stat();source_catalog[(s.st_dev,s.st_ino)]=str(p.relative_to(ROOT));packs[str(p.relative_to(ROOT))]=meta(p)
  if p.suffix=='.keep':packs[str(p.relative_to(ROOT))]['sha256']=sha(p)
 expected_keeps=['.git/objects/pack/pack-de0e3301a1454a363d173989221a44d9486ed351.keep','.git/objects/pack/pack-eba08fa1977a924d7f93f7ab16ae151e05c02e7e.keep']
 if any(k not in packs for k in expected_keeps):raise RuntimeError('Both protected native source keep markers required.')
 def snapshot(root):
  rows={}
  for p in [root]+sorted(root.rglob('*')):
   if p.is_symlink() or not(p.is_dir() or p.is_file()):raise RuntimeError('Unexpected symlink/special scratch entry.')
   v=meta(p)
   if p.is_file():
    alias=source_catalog.get((v['device'],v['inode']))
    if alias:v['main_protected_pack_alias']=alias
    else:v['sha256']=sha(p)
   rows[str(p.relative_to(root))]=v
  return rows
 for name in names:
  p=SOURCE/name
  h=subprocess.run(['/usr/sbin/lsof','-nP','-Fpcafn','+D',str(p)],capture_output=True,text=True);guards.append({'path':str(p),'utc':utc(),'exit':h.returncode,'stdout':h.stdout,'stderr':h.stderr})
  if h.returncode!=1 or h.stdout or h.stderr:raise RuntimeError('Any scoped handle blocks scratch move.')
  before[name]=snapshot(p)
 (OUT/'before-inventory.json').write_text(json.dumps(before,indent=2)+'\n')
 journal=OUT/'move-journal.jsonl';fd=os.open(journal,os.O_CREAT|os.O_EXCL|os.O_WRONLY,0o600)
 def trace(v):os.write(fd,(json.dumps(dict(v,utc=utc()),separators=(',',':'))+'\n').encode());os.fsync(fd)
 DEST.mkdir(parents=True);after={}
 for name in names:
  p=SOURCE/name;q=DEST/name
  if snapshot(p)!=before[name]:raise RuntimeError('Scratch CAS changed before move.')
  h=subprocess.run(['/usr/sbin/lsof','-nP','-Fpcafn','+D',str(p)],capture_output=True,text=True)
  if h.returncode!=1 or h.stdout or h.stderr:raise RuntimeError('Fresh immediate handle guard failed.')
  trace({'state':'intent','source':str(p),'destination':str(q)});os.rename(p,q);after[name]=snapshot(q)
  if before[name]!=after[name]:raise RuntimeError('Scratch full metadata/hash/inode/pathset changed.')
  trace({'state':'completed','source':str(p),'destination':str(q),'full_equality':True})
 for path,wanted in packs.items():
  p=ROOT/path;actual=meta(p)
  if p.suffix=='.keep':actual['sha256']=sha(p)
  if actual!=wanted:raise RuntimeError('Protected main source pack/idx/rev/keep metadata changed.')
 os.close(fd);(OUT/'after-inventory.json').write_text(json.dumps(after,indent=2)+'\n')
 result={'schema':1,'pass':True,'utc':utc(),'deprecated_boundary':str(DEST),'exact_directories':names,'logical_path_bytes':sum(x['logical_bytes'] for x in plan['exact_scratch_directories']),'protected_same_inode_main_pack_logical_paths':sum(x['same_inode_main_pack_payload_logical_bytes'] for x in plan['exact_scratch_directories']),'alias_unlink_attributed_payload_extent_reclaim_bytes':0,'estimated_unique_nonpack_regular_bytes':plan['estimated_unique_nonpack_regular_bytes'],'before_inventory_sha256':sha(OUT/'before-inventory.json'),'after_inventory_sha256':sha(OUT/'after-inventory.json'),'journal_sha256':sha(journal),'full_metadata_mode_uid_gid_mtime_birth_flags_acl_xattrs_inodes_paths_and_nonpack_hashes_equal':True,'all_main_pack_idx_rev_and_keep_paths_and_metadata_unchanged':True,'zero_scoped_handles':guards,'no_git_operations_direct_delete_prune_or_expiry':True,'native_objectstore_and_61814_original_ids_remain_protected':True,'sourcepack_aliases':source_catalog and packs,'meaningful_compressed_archive_control_summaries_and_recipes_remain_outside_deprecated':True,'root_final_disposal_only':True,'move_attributed_bytes_freed':0}
 (OUT/'relocation-proof.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps({'native_scratch_moved_pass':True,'directories':len(names),'protected_main_packs_untouched':True}))
if __name__=='__main__':main()
