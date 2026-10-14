#!/usr/bin/env python3
"""Finish/check the owned bytecode restore after a metadata-row adapter stopped."""
import hashlib,importlib.util,json,os,sys,tarfile
from pathlib import Path
sys.dont_write_bytecode=True
ROOT=Path('~/Documents/Dev/BalloonSpace');ARC=ROOT/'data/archives/gitai-current-preservation-20261014';OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches'
spec=importlib.util.spec_from_file_location('h',ARC/'preserve_historical_batches.py');h=importlib.util.module_from_spec(spec);spec.loader.exec_module(h)
recipes={n:(ARC/'recovery-recipes'/n).read_bytes() for n in h.RECIPE_SHA256};cap,apply,mr=h.load_recipes(recipes,ARC/'recovery-recipes')
carrier=ARC/'generated-recipe-bytecode-history.tar.xz';mp=ARC/'generated-recipe-bytecode-history.json';mb=mp.read_bytes();meta=json.loads(mb);rows=meta['entries'];dest=OUT/'generated-bytecode-restoration';checks=[];identities=set();seen=set();rootfd=h.open_dir(ROOT)
with tarfile.open(carrier,'r:xz') as t:
 for member in t:
  if member.name=='metadata.json':
   if t.extractfile(member).read()!=mb:raise RuntimeError('Archived bytecode metadata differs')
   continue
  rel=member.name[len('payload/'):].rstrip('/');row=rows[rel];seen.add(rel);p=dest/rel
  if row['metadata']['type']=='regular_file':
   data=t.extractfile(member).read()
   if hashlib.sha256(data).hexdigest()!=row['sha256'] or p.read_bytes()!=data:raise RuntimeError('Actual bytecode restore not from archive')
if seen!=set(rows):raise RuntimeError('Bytecode pathset differs')
for rel in sorted(rows,key=lambda p:(p.count('/'),p),reverse=True):
 row=rows[rel];p=dest/rel;fd=os.open(p,h.DIR_FLAGS if row['metadata']['type']=='directory' else h.FILE_FLAGS)
 try:h.apply_full_metadata_fd(fd,row['metadata'],cap,apply,mr)
 finally:os.close(fd)
for rel,row in rows.items():
 p=dest/rel;fd=os.open(p,h.DIR_FLAGS if row['metadata']['type']=='directory' else h.FILE_FLAGS)
 try:
  if row['metadata']['type']=='regular_file' and h.fd_hash(fd)!=(row['sha256'],row['bytes']):raise RuntimeError('Actual bytecode disk body differs')
  h.apply_full_metadata_fd(fd,row['metadata'],cap,apply,mr);actual=cap.capture_fd(fd)
  if apply._normalize_for_compare(actual)!=apply._normalize_for_compare(row['metadata']):raise RuntimeError('Actual bytecode metadata differs')
  s=os.fstat(fd);old=row['metadata'];ident=(s.st_dev,s.st_ino)
  if ident==(old['device'],old['inode']) or ident in identities or (old['type']=='regular_file' and s.st_nlink!=1):raise RuntimeError('Bytecode private inode differs')
  identities.add(ident);checks.append({'path':rel,'body_full_macmetadata_original_times_private_inode_pass':True,'restored_inode':s.st_ino})
 finally:os.close(fd)
 if h.source_norm(h.capture_entry(rootfd,rel,cap),apply)!=h.source_norm(row['metadata'],apply):raise RuntimeError('Original cache drifted beyond read atime')
result={'schema':1,'pass':True,'utc':h.utc(),'carrier':str(carrier.relative_to(ROOT)),'carrier_bytes':carrier.stat().st_size,'carrier_sha256':hashlib.sha256(carrier.read_bytes()).hexdigest(),'metadata':str(mp.relative_to(ROOT)),'metadata_sha256':hashlib.sha256(mb).hexdigest(),'cache_dirs':meta['cache_dirs'],'file_count':sum(r['metadata']['type']=='regular_file' for r in rows.values()),'logical_bytes':sum(r.get('bytes',0) for r in rows.values()),'actual_restore_directory':str(dest.relative_to(ROOT)),'checks':checks,'all_source_content_and_full_non_atime_metadata_unchanged':True,'all_actual_restored_body_full_metadata_private_inode_pass':True,'source_mutation_or_delete':False,'opaque_code_not_executed':True,'initial_adapter_failure_source_unchanged':True}
with (OUT/'generated-bytecode-conservation-proof.json').open('x') as f:json.dump(result,f,indent=2);f.write('\n');f.flush();os.fsync(f.fileno())
os.close(rootfd);print(json.dumps({'pass':True,'files':result['file_count'],'logical_bytes':result['logical_bytes'],'carrier_bytes':result['carrier_bytes'],'carrier_sha256':result['carrier_sha256']}))
