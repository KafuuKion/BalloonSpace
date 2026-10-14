#!/usr/bin/env python3
"""Restore conservative recipe bytecode history as opaque bytes, never execute it."""
import argparse,hashlib,importlib.util,json,os,sys,tarfile
from pathlib import Path
sys.dont_write_bytecode=True
def main():
 p=argparse.ArgumentParser(description=__doc__);p.add_argument('--destination',required=True);a=p.parse_args()
 arc=Path(__file__).absolute().parent;root=arc.parents[2]
 program=arc/'preserve_historical_batches.py'
 if hashlib.sha256(program.read_bytes()).hexdigest()!='58050f871b6faa816169fc2a008dcafb03e1b82e4a06a5485df7febf260f10aa':raise RuntimeError('Frozen metadata helper pin differs')
 spec=importlib.util.spec_from_file_location('h',program);h=importlib.util.module_from_spec(spec);spec.loader.exec_module(h);h.PROJECT=root;h.FLOOR=10*1024**3
 cap,apply,mr=h.load_recipes({n:h.read_exact_file(arc/'recovery-recipes'/n,2*1024**2) for n in h.RECIPE_SHA256},arc/'recovery-recipes')
 carrier=arc/'generated-recipe-bytecode-history.tar.xz';mb=h.read_exact_file(arc/'generated-recipe-bytecode-history.json',4*1024**2)
 if hashlib.sha256(carrier.read_bytes()).hexdigest()!='cf52d8ddac8584674eb6534e78d4ec7b48196fec2e91ad32ab27fa6c410a30f8':raise RuntimeError('Bytecode carrier pin differs')
 rows=json.loads(mb)['entries'];dest,dfd=h.new_data_directory(a.destination)
 seen=set();checks=[];identities=set()
 try:
  h.guard(dfd,1024**2)
  for rel,row in sorted(rows.items(),key=lambda kv:(kv[0].count('/'),kv[0])):
   h.components(rel);target=dest/rel;target.parent.mkdir(parents=True,exist_ok=True)
   if row['metadata']['type']=='directory':target.mkdir(mode=0o700)
  with tarfile.open(carrier,'r:xz') as t:
   for member in t:
    if member.name=='metadata.json':
     if t.extractfile(member).read()!=mb:raise RuntimeError('Archived bytecode metadata differs')
     continue
    if not member.name.startswith('payload/') or member.linkname:raise RuntimeError('Unexpected bytecode member')
    rel=member.name[len('payload/'):].rstrip('/');h.components(rel);row=rows[rel]
    if rel in seen:raise RuntimeError('Duplicate bytecode member')
    seen.add(rel)
    if row['metadata']['type']=='regular_file':
     data=t.extractfile(member).read()
     if len(data)!=row['bytes'] or hashlib.sha256(data).hexdigest()!=row['sha256']:raise RuntimeError('Bytecode archive body differs')
     fd=h.open_at(dfd,rel,create=True)
     try:
      view=memoryview(data)
      while view:
       n=os.write(fd,view)
       if n<=0:raise RuntimeError('Short bytecode restore write')
       view=view[n:]
      os.fsync(fd)
     finally:os.close(fd)
  if seen!=set(rows):raise RuntimeError('Bytecode member set differs')
  for rel,row in sorted(rows.items(),key=lambda kv:(kv[0].count('/'),kv[0]),reverse=True):
   fd=h.open_at(dfd,rel,directory=row['metadata']['type']=='directory')
   try:h.apply_full_metadata_fd(fd,row['metadata'],cap,apply,mr)
   finally:os.close(fd)
  for rel,row in rows.items():
   fd=h.open_at(dfd,rel,directory=row['metadata']['type']=='directory')
   try:
    if row['metadata']['type']=='regular_file' and h.fd_hash(fd)!=(row['sha256'],row['bytes']):raise RuntimeError('Actual bytecode disk hash differs')
    h.apply_full_metadata_fd(fd,row['metadata'],cap,apply,mr);actual=cap.capture_fd(fd)
    if apply._normalize_for_compare(actual)!=apply._normalize_for_compare(row['metadata']):raise RuntimeError('Actual bytecode fullmetadata differs')
    s=os.fstat(fd);old=row['metadata'];ident=(s.st_dev,s.st_ino)
    if ident==(old['device'],old['inode']) or ident in identities or (old['type']=='regular_file' and s.st_nlink!=1):raise RuntimeError('Bytecode restore not private')
    identities.add(ident);checks.append({'path':rel,'body_fullmetadata_private_inode_immediate_original_times_pass':True})
   finally:os.close(fd)
  result={'schema':1,'pass':True,'utc':h.utc(),'archive_sha256':'cf52d8ddac8584674eb6534e78d4ec7b48196fec2e91ad32ab27fa6c410a30f8','metadata_sha256':hashlib.sha256(mb).hexdigest(),'entry_count':len(rows),'file_count':17,'logical_regular_bytes':644484,'actual_new_restore':str(dest),'opaque_bytes_not_executed':True,'source_git_config_registry_or_cache_read':False,'checks':checks}
  proof=dest.parent/(dest.name+'-restoration-proof.json')
  with proof.open('x') as f:json.dump(result,f,indent=2);f.write('\n');f.flush();os.fsync(f.fileno())
  print(json.dumps({'pass':True,'proof':str(proof),'files':17,'logical_bytes':644484}))
 finally:os.close(dfd)
if __name__=='__main__':main()
