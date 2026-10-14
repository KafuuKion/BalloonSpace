#!/usr/bin/env python3
"""Retire exactly approved expanded metadata already really restored from frozen xz; no deletion."""
import datetime,hashlib,json,os,stat,subprocess
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace');OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle';ARC=ROOT/'data/archives/worktree-conservation-20261014';DEST=ROOT/'__deprecated/storage-consolidation-20261014/worktree-expanded-metadata';NAMES=['status-mapping','history','file-mapping','__pycache__']
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def snapshot(p):
 rows={}
 def visit(x):
  s=x.lstat();r={'device':s.st_dev,'inode':s.st_ino,'mode':s.st_mode,'uid':s.st_uid,'gid':s.st_gid,'size':s.st_size,'mtime_ns':s.st_mtime_ns,'flags':s.st_flags,'birthtime':s.st_birthtime,'type':'file' if stat.S_ISREG(s.st_mode) else 'directory' if stat.S_ISDIR(s.st_mode) else 'unsupported'}
  if r['type']=='unsupported':raise RuntimeError('Unexpected symlink/special entry in approved metadata.')
  if r['type']=='file':r['sha256']=sha(x)
  rows[str(x.relative_to(p))]=r
  if r['type']=='directory':
   for child in sorted(x.iterdir()):visit(child)
 visit(p);return rows

def main():
 proof=json.loads((OUT/'final-evidence-restoration-proof.json').read_text());mp=ARC/'final-evidence-and-recipes-members.json'
 if not proof.get('pass') or not proof.get('real_extraction_test') or sha(mp)!=proof['member_manifest_sha256']:raise RuntimeError('Pinned complete archive restoration proof required.')
 manifest=json.loads(mp.read_text());members={m['name']:m for m in manifest['members']};restore=Path(proof['restore_test_namespace'])
 if DEST.exists():raise RuntimeError('New exact deprecated namespace required.')
 records={};handles=[];mapping=[]
 for name in NAMES:
  source=OUT/name
  if not source.is_dir() or source.is_symlink():raise RuntimeError('Exact approved metadata directory absent/symlink.')
  h=subprocess.run(['/usr/sbin/lsof','-nP','-Fpcafn','+D',str(source)],capture_output=True,text=True);r={'utc':utc(),'source':str(source),'exit':h.returncode,'stdout':h.stdout,'stderr':h.stderr};handles.append(r)
  if h.stdout or h.stderr or h.returncode!=1:raise RuntimeError('Any process handle blocks exact metadata retirement.')
  rows=snapshot(source)
  for path,row in rows.items():
   if row['type']!='file':continue
   member='evidence/'+name+'/'+path
   if name=='__pycache__' or Path(path).suffix=='.pyc':
    if Path(path).suffix!='.pyc':raise RuntimeError('Nonbytecode generated cache entry requires preservation.')
    mapping.append({'source':str((source/path).relative_to(ROOT)),'disposition':'newly generated Python bytecode; reproducible from conserved source scripts; no unique source body','sha256':row['sha256'],'bytes':row['size']});continue
   m=members.get(member);q=restore/member
   if not m or m['bytes']!=row['size'] or m['sha256']!=row['sha256'] or not q.is_file() or sha(q)!=m['sha256']:raise RuntimeError('Expanded source has no exact really extracted frozen member:'+member)
   mapping.append({'source':str((source/path).relative_to(ROOT)),'archive_member':member,'sha256':row['sha256'],'bytes':row['size'],'actual_full_archive_extracted_member_hash_verified':True})
  records[name]=rows
 journal=OUT/'raw-evidence-retirement-journal.jsonl';fd=os.open(journal,os.O_CREAT|os.O_EXCL|os.O_WRONLY,0o600)
 def trace(r):os.write(fd,(json.dumps(dict(r,utc=utc()),separators=(',',':'))+'\n').encode());os.fsync(fd)
 DEST.mkdir(parents=True)
 for name in NAMES:
  source=OUT/name;target=DEST/name
  if snapshot(source)!=records[name]:raise RuntimeError('Expanded evidence CAS changed before move.')
  h=subprocess.run(['/usr/sbin/lsof','-nP','-Fpcafn','+D',str(source)],capture_output=True,text=True)
  if h.stdout or h.stderr or h.returncode!=1:raise RuntimeError('Fresh final process guard blocks move.')
  trace({'state':'intent','kind':'samevolume-native-filesystem-rename','source':str(source),'destination':str(target)});os.rename(source,target);after=snapshot(target)
  if records[name]!=after:raise RuntimeError('Metadata bytes/pathset/inodes/owners/modes/timestamps changed during rename.')
  trace({'state':'completed','source':str(source),'destination':str(target),'all_file_hashes_and_pathsets_metadata_inodes_equal':True})
 os.close(fd)
 result={'schema':1,'pass':True,'completed_utc':utc(),'deprecated_boundary':str(DEST),'approved_exact_directories':NAMES,'files':mapping,'file_count':len(mapping),'logical_regular_bytes':sum(m['bytes'] for m in mapping),'archive':proof['archive'],'archive_sha256':proof['archive_sha256'],'member_manifest_sha256':proof['member_manifest_sha256'],'real_restoration_receipt':'data/investigations/storage-consolidation-20261014/worktree-lifecycle/final-evidence-restoration-proof.json','full_frozen_member_byte_CAS_and_really_extracted_hashes_pass':True,'all_metadata_pathsets_and_private_inodes_unchanged':True,'no_delete_or_git_operation':True,'fresh_zero_handles':handles,'journal_sha256':sha(journal),'meaningful_compressed_evidence_and_recipes_remain_outside_deprecated':True,'root_owns_final_disposal':True,'attributed_bytes_freed':0,'historical_source_paths_not_silently_rewritten':True}
 (OUT/'raw-evidence-retirement-proof.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps({'retired_metadata_pass':True,'file_count':len(mapping),'logical_bytes':result['logical_regular_bytes']}))
if __name__=='__main__':main()
