#!/usr/bin/env python3
"""Independent read-only verifier for a completed exact forensic-evidence move.

This is intentionally not run during pre-move review. It hashes opaque bodies only;
it never decodes them, mutates files, invokes Git, or deletes anything.
"""
import errno, gzip, hashlib, json, os, stat, sys
from pathlib import Path
from datetime import datetime, timezone
ROOT=Path('~/Documents/Dev/BalloonSpace')
BASE=ROOT/'data/investigations/storage-consolidation-20261014'
OUT=BASE/'worktree-lifecycle/forensic-evidence-retirement'
DEST=ROOT/'__deprecated/storage-consolidation-20261014/worktree-forensic-evidence'
AI=ROOT/'data/archives/gitai-current-preservation-20261014/recovery-recipes'
sys.path.insert(0,str(AI))
import capture_source_metadata as cap
import apply_source_metadata as apply
SELECTION_SHA='8443227bfb00673836d83be1591bb1dfde405e1c5e2df10d7ff23bcf310c289d'
ARCHIVE_SHA='a6a92e3160ea91aea59e5145a04b7626cd074f78c396c75786d8443bedd4e890'
MEMBERS_SHA='c8062376715ed1c14d5a8d8c6573dc6ff4fc558a8cb97cadeec2486045ff0863'
COUNT=496
BYTES=341982307
OUTPUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-preservation-74262/independent-review/forensic-evidence-postmove-review.json'
def utc(): return datetime.now(timezone.utc).isoformat()
def file_sha(path):
 h=hashlib.sha256()
 with path.open('rb') as f:
  for b in iter(lambda:f.read(1024*1024),b''):h.update(b)
 return h.hexdigest()
def open_dir_chain(path):
 fd=os.open('/',cap.DIR_FLAGS)
 try:
  for part in Path(path).parts[1:]:
   nxt=os.open(part,cap.DIR_FLAGS,dir_fd=fd);os.close(fd);fd=nxt
  return fd
 except Exception:
  os.close(fd);raise
def metadata(row,with_ctime=False):
 n=apply._normalize_for_compare(row);n.pop('atime_ns',None)
 s=row.get('lstat_after') or row.get('after') or row
 n.update(inode=s['inode'],device=s['device'],size_bytes=s['size_bytes'],type=s['type'],nlink=s['nlink'])
 if with_ctime:n['ctime_ns']=s['ctime_ns']
 return n
def pathset(root):
 out={'.'}
 def walk(directory,rel):
  with os.scandir(directory) as it:
   for ent in it:
    child=ent.name if rel=='.' else rel+'/'+ent.name
    st=ent.stat(follow_symlinks=False)
    if stat.S_ISLNK(st.st_mode):raise RuntimeError('Unexpected symlink at destination: '+child)
    if not (stat.S_ISDIR(st.st_mode) or stat.S_ISREG(st.st_mode)):raise RuntimeError('Unexpected special entry at destination: '+child)
    out.add(child)
    if stat.S_ISDIR(st.st_mode):walk(Path(ent.path),child)
 walk(root,'.')
 return out
def write_new(path,content):
 parent=open_dir_chain(path.parent)
 try:fd=os.open(path.name,os.O_WRONLY|os.O_CREAT|os.O_EXCL|os.O_NOFOLLOW,0o600,dir_fd=parent)
 finally:os.close(parent)
 with os.fdopen(fd,'w') as f:f.write(content);f.flush();os.fsync(f.fileno())

def main():
 if sys.argv[1:]!=['--verify-after-move']:
  raise SystemExit('Verifier is read-only and only runs after a completed move with --verify-after-move.')
 if os.path.lexists(OUTPUT):raise RuntimeError('Refusing to overwrite an existing independent post-move report.')
 selection_path=OUT/'selection-draft.json';proof_path=OUT/'proof.json';plan_path=OUT/'plan.json';journal_path=OUT/'journal.jsonl';orig_path=OUT/'original-metadata.json';after_path=OUT/'after-metadata.json'
 if file_sha(selection_path)!=SELECTION_SHA:raise RuntimeError('Pinned selection SHA mismatch.')
 selection=json.loads(selection_path.read_text());rows=selection['selected'];expected={x['source_path']:x for x in rows}
 if len(rows)!=COUNT or sum(x['bytes'] for x in rows)!=BYTES or len(expected)!=COUNT:raise RuntimeError('Pinned selection count/bytes/pathset mismatch.')
 proof=json.loads(proof_path.read_text());plan=json.loads(plan_path.read_text())
 if not proof.get('pass') or proof.get('files')!=COUNT or proof.get('logical_bytes')!=BYTES or proof.get('destination')!=str(DEST):raise RuntimeError('Mover proof is missing or does not describe the approved exact move.')
 if proof.get('selection_sha256')!=SELECTION_SHA or proof.get('archive_sha256')!=ARCHIVE_SHA or proof.get('member_manifest_sha256')!=MEMBERS_SHA:raise RuntimeError('Mover proof archive or selection pins mismatch.')
 for path,key in [(plan_path,'plan_sha256'),(journal_path,'journal_sha256'),(orig_path,'original_metadata_sha256'),(after_path,'after_metadata_sha256')]:
  if file_sha(path)!=proof.get(key):raise RuntimeError('Mover receipt hash mismatch: '+path.name)
 if plan.get('exact_files')!=rows or plan.get('archive_sha256')!=ARCHIVE_SHA or plan.get('member_manifest_sha256')!=MEMBERS_SHA:raise RuntimeError('Plan differs from pinned selection or archive.')
 orig=json.loads(orig_path.read_text());after=json.loads(after_path.read_text())
 if set(orig)!=set(expected) or set(after)!=set(expected):raise RuntimeError('Before/after metadata inventories do not exactly cover selection.')
 journal=[json.loads(line) for line in journal_path.read_text().splitlines() if line.strip()]
 events={}
 for item in journal:events.setdefault(item['source'],[]).append(item)
 rootfd=open_dir_chain(ROOT)
 try:
  for rel,x in expected.items():
   source=BASE/rel;dest=DEST/rel
  # Open all path ancestors without following links; source leaf must be absent.
   sparent=open_dir_chain(source.parent)
   try:
    try:os.stat(source.name,dir_fd=sparent,follow_symlinks=False)
    except FileNotFoundError:pass
    else:raise RuntimeError('Original source leaf still exists: '+rel)
   finally:os.close(sparent)
   a=orig[rel];b=after[rel]
   before=metadata(a,True);post=metadata(b,True)
  # Rename may change ctime; all other identity and recoverable metadata must remain exact.
   before.pop('ctime_ns',None);post.pop('ctime_ns',None)
   if before!=post:raise RuntimeError('Before/after metadata differs beyond ctime/atime: '+rel)
   if a['lstat_after']['ctime_ns'] is None or b['lstat_after']['ctime_ns'] is None:raise RuntimeError('Missing captured ctime: '+rel)
   actual=cap.capture_path_nofollow(dest)
   actual_vs_after=metadata(actual,True);saved_after=metadata(b,True)
   if actual_vs_after!=saved_after:raise RuntimeError('Current destination metadata differs from saved after-inventory: '+rel)
   parent,leaf=cap.nofollow_open(rootfd,str(dest.relative_to(ROOT)))
   try:fd=os.open(leaf,cap.FILE_FLAGS,dir_fd=parent)
   finally:os.close(parent)
   h=hashlib.sha256();size=0
   with os.fdopen(fd,'rb') as f:
    if metadata(cap.capture_fd(f.fileno()),True)!=metadata(actual,True):raise RuntimeError('Opened moved file differs from current no-follow metadata: '+rel)
    for chunk in iter(lambda:f.read(1024*1024),b''):h.update(chunk);size+=len(chunk)
    if metadata(cap.capture_fd(f.fileno()),True)!=metadata(actual,True):raise RuntimeError('Moved file metadata/identity changed while hashing: '+rel)
   if metadata(cap.capture_path_nofollow(dest),True)!=metadata(actual,True):raise RuntimeError('Destination literal path changed during hash: '+rel)
   if (size,h.hexdigest())!=(x['bytes'],x['sha256']):raise RuntimeError('Moved opaque body hash/size differs from pinned selection: '+rel)
   ev=events.get(str(source),[])
   if [v['state'] for v in ev]!=['intent','completed'] or any(v.get('sha256')!=x['sha256'] for v in ev):raise RuntimeError('Journal does not contain one matching intent/completion pair: '+rel)
 finally:os.close(rootfd)
 # Confirm exact destination path set, including only required parent directories.
 expected_tree={'.'}
 for rel in expected:
  p=Path(rel)
  for parent in p.parents:
   if str(parent)=='.':continue
   expected_tree.add(str(parent))
  expected_tree.add(rel)
 actual_tree=pathset(DEST)
 if actual_tree!=expected_tree:raise RuntimeError('Destination directory tree/pathset differs from exact selected files.')
 report={'schema':1,'pass':True,'review':'PASS','completed_utc':utc(),'scope':'Post-move read-only independent verification. Hashes opaque candidate bodies only; does not decode them, write source/destination files, invoke Git, or delete anything.','mover_script_sha256':'1bb3af7ab96544b3a445faa0f56a538cbb4d75eaf79fa44504709331f5ca88bc','selection_sha256':SELECTION_SHA,'archive_sha256':ARCHIVE_SHA,'member_manifest_sha256':MEMBERS_SHA,'files_verified':COUNT,'logical_bytes_verified':BYTES,'source_absent_count':COUNT,'before_after_full_metadata_inventory_equal_except_ctime_and_atime':True,'current_destination_metadata_matches_saved_after_inventory':True,'all_opaque_body_hashes_and_sizes_match_selection':True,'journal_intent_completion_pairs_verified':COUNT,'destination_pathset_exact':True,'no_delete_or_git_operation':True}
 write_new(OUTPUT,json.dumps(report,indent=2)+'\n')
 print(json.dumps(report))
if __name__=='__main__':main()
