#!/usr/bin/env python3
"""Opaque preservation + real restoration of eight generated recipe cache dirs.

Includes stale recipe bytecode conservatively; no code objects are executed.
This allows cache retirement without assuming stale code equals current source.
"""
import gzip,hashlib,importlib.util,io,json,lzma,os,sys,tarfile
from pathlib import Path
sys.dont_write_bytecode=True
ROOT=Path('~/Documents/Dev/BalloonSpace')
ARC=ROOT/'data/archives/gitai-current-preservation-20261014'
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches'
spec=importlib.util.spec_from_file_location('h',ARC/'preserve_historical_batches.py');h=importlib.util.module_from_spec(spec);spec.loader.exec_module(h)
recipes={n:(ARC/'recovery-recipes'/n).read_bytes() for n in h.RECIPE_SHA256};cap,apply,mr=h.load_recipes(recipes,ARC/'recovery-recipes')
paths=[ARC/'__pycache__',ARC/'recovery-recipes/__pycache__']+[ARC/f'historical-remainder-{n:03d}/recipes/__pycache__' for n in range(1,7)]
rootfd=h.open_dir(ROOT);rows={};body={};source_before={}
for d in paths:
 rel=str(d.relative_to(ROOT));rows[rel]={'metadata':h.capture_entry(rootfd,rel,cap)}
 for p in sorted(d.iterdir()):
  if not p.name.endswith('.pyc') or not p.is_file() or p.is_symlink():raise RuntimeError('Unexpected cache member')
  rel=str(p.relative_to(ROOT));meta=h.capture_entry(rootfd,rel,cap);fd=h.open_at(rootfd,rel)
  try:
   data=b''
   while True:
    b=os.read(fd,65536)
    if not b:break
    data+=b
   if len(data)>1024**2 or h.source_norm(cap.capture_fd(fd),apply)!=h.source_norm(meta,apply):raise RuntimeError('Bytecode cache stability/bound failed')
  finally:os.close(fd)
  rows[rel]={'metadata':meta,'bytes':len(data),'sha256':hashlib.sha256(data).hexdigest()};body[rel]=data
metadata={'schema':1,'generated_recipe_bytecode_only':True,'opaque_not_executed':True,'cache_dirs':[str(d.relative_to(ROOT)) for d in paths],'entries':rows,'raw_source_controls_preserved':True,'stale_bytecode_conservatively_preserved':True}
mb=h.encoded(metadata);carrier=ARC/'generated-recipe-bytecode-history.tar.xz';metadata_path=ARC/'generated-recipe-bytecode-history.json'
if carrier.exists() or metadata_path.exists():raise RuntimeError('Existing bytecode conservation packet')
with carrier.open('xb') as raw,lzma.LZMAFile(raw,'w',preset=9) as xz,tarfile.open(fileobj=xz,mode='w|') as t:
 for rel,row in rows.items():
  ti=tarfile.TarInfo('payload/'+rel);ti.mtime=0;ti.uid=ti.gid=0;ti.mode=0o700 if row['metadata']['type']=='directory' else 0o600
  if row['metadata']['type']=='directory':ti.type=tarfile.DIRTYPE;t.addfile(ti)
  else:ti.size=len(body[rel]);t.addfile(ti,io.BytesIO(body[rel]))
 ti=tarfile.TarInfo('metadata.json');ti.size=len(mb);ti.mode=0o600;t.addfile(ti,io.BytesIO(mb))
with metadata_path.open('xb') as f:f.write(mb);f.flush();os.fsync(f.fileno())
dest=OUT/'generated-bytecode-restoration';dest.mkdir(mode=0o700);seen=set();identities=set()
with tarfile.open(carrier,'r:xz') as t:
 for member in t:
  if member.name=='metadata.json':
   if t.extractfile(member).read()!=mb:raise RuntimeError('Bytecode archived metadata differs')
   continue
  if not member.name.startswith('payload/') or member.linkname:raise RuntimeError('Unexpected bytecode member')
  rel=member.name[len('payload/'):].rstrip('/');row=rows[rel]
  if rel in seen:raise RuntimeError('Duplicate bytecode member')
  seen.add(rel);p=dest/rel;p.parent.mkdir(parents=True,exist_ok=True)
  if row['metadata']['type']=='directory':p.mkdir(mode=0o700)
  else:
   data=t.extractfile(member).read()
   if len(data)!=row['bytes'] or hashlib.sha256(data).hexdigest()!=row['sha256']:raise RuntimeError('Bytecode restored body differs')
   with p.open('xb') as f:f.write(data);f.flush();os.fsync(f.fileno())
if seen!=set(rows):raise RuntimeError('Bytecode member set differs')
for rel in sorted(rows,key=lambda p:(p.count('/'),p),reverse=True):
 row=rows[rel];p=dest/rel;fd=os.open(p,h.DIR_FLAGS if row['metadata']['type']=='directory' else h.FILE_FLAGS)
 try:h.apply_full_metadata_fd(fd,row,cap,apply,mr)
 finally:os.close(fd)
checks=[]
for rel,row in rows.items():
 p=dest/rel;fd=os.open(p,h.DIR_FLAGS if row['metadata']['type']=='directory' else h.FILE_FLAGS)
 try:
  if row['metadata']['type']=='regular_file':
   got=h.fd_hash(fd)
   if got!=(row['sha256'],row['bytes']):raise RuntimeError('Actual bytecode disk hash differs')
  h.apply_full_metadata_fd(fd,row,cap,apply,mr)
  actual=cap.capture_fd(fd)
  if apply._normalize_for_compare(actual)!=apply._normalize_for_compare(row['metadata']):raise RuntimeError('Actual bytecode fullmetadata differs')
  s=os.fstat(fd);original=row['metadata']
  if (s.st_dev,s.st_ino)==(original['device'],original['inode']) or (row['metadata']['type']=='regular_file' and s.st_nlink!=1):raise RuntimeError('Bytecode restore is not private')
  if (s.st_dev,s.st_ino) in identities:raise RuntimeError('Shared restored inode')
  identities.add((s.st_dev,s.st_ino));checks.append({'path':rel,'full_metadata_body_private_inode_pass':True,'restored_inode':s.st_ino})
 finally:os.close(fd)
 for_source=h.capture_entry(rootfd,rel,cap)
 if h.source_norm(for_source,apply)!=h.source_norm(row['metadata'],apply):raise RuntimeError('Original cache changed during archive/restore')
result={'schema':1,'pass':True,'utc':h.utc(),'carrier':str(carrier.relative_to(ROOT)),'carrier_bytes':carrier.stat().st_size,'carrier_sha256':hashlib.sha256(carrier.read_bytes()).hexdigest(),'metadata':str(metadata_path.relative_to(ROOT)),'metadata_sha256':hashlib.sha256(mb).hexdigest(),'cache_dirs':metadata['cache_dirs'],'file_count':len(body),'logical_bytes':sum(len(b) for b in body.values()),'actual_restore_directory':str(dest.relative_to(ROOT)),'checks':checks,'all_source_content_and_full_non_atime_metadata_unchanged':True,'all_actual_restored_body_full_metadata_private_inode_pass':True,'source_mutation_or_delete':False,'code_executed':False}
with (OUT/'generated-bytecode-conservation-proof.json').open('x') as f:json.dump(result,f,indent=2);f.write('\n');f.flush();os.fsync(f.fileno())
os.close(rootfd);print(json.dumps({'pass':True,'carrier_bytes':result['carrier_bytes'],'files':len(body),'logical_bytes':result['logical_bytes']}))
