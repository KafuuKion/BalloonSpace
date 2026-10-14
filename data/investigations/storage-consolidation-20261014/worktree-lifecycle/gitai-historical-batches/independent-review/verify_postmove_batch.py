#!/usr/bin/env python3
"""Independent post-move verifier for one sealed historical GitAI batch; hashes only opaque payload bytes."""
import os,stat,json,gzip,hashlib,importlib.util,sys
from pathlib import Path
from datetime import datetime,timezone
ROOT=Path('~/Documents/Dev/BalloonSpace')
BASE=Path('data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches')
OUT=BASE/'independent-review'
N=sys.argv[1]
if N not in {'005','006'}: raise SystemExit('only sealed requested batches 005/006')
B=f'historical-remainder-{N}'; M=BASE/'moves'/B
move=json.load(open(M/'relocation-proof.json')); ledger=json.load(open(M/'rehydration-ledger-entry.json')); manifest=json.load(open(f'data/archives/gitai-current-preservation-20261014/{B}/manifest.json')); core=manifest['core']
assert move['pass'] is True and move['batch_id']==B
for key,file in [('source_before_receipt','source-before.json.gz'),('source_and_image_after_receipt','source-and-image-after.json.gz'),('image_before_receipt','image-before.json.gz')]:
 rec=move[key]; raw=(M/file).read_bytes(); assert len(raw)==rec['bytes'] and hashlib.sha256(raw).hexdigest()==rec['sha256']
sb=json.load(gzip.open(M/'source-before.json.gz','rt')); after=json.load(gzip.open(M/'source-and-image-after.json.gz','rt')); ib=json.load(gzip.open(M/'image-before.json.gz','rt'))
image_src=Path(ledger['restoration_test_image_source']).relative_to(ROOT).as_posix(); image_dest=Path(ledger['restoration_test_image_destination'])
spec=importlib.util.spec_from_file_location('cap_'+N,f'data/archives/gitai-current-preservation-20261014/{B}/recipes/capture_source_metadata.py'); cap=importlib.util.module_from_spec(spec); spec.loader.exec_module(cap)
def capture(path):
 c=cap.capture_path_nofollow(path); s=c['lstat_after']; n={'type':s['type'],'mode':s['mode'],'uid':s['uid'],'gid':s['gid'],'flags':s.get('flags',0),'atime_ns':s['atime_ns'],'mtime_ns':s['mtime_ns'],'ctime_ns':s['ctime_ns'],'device':s['device'],'inode':s['inode'],'nlink':s['nlink'],'size_bytes':s['size_bytes'],'blocks512':s.get('blocks512'),'birthtime_ns':c.get('birthtime_ns_exact'),'acl':c.get('acl'),'xattrs':c.get('xattrs')}; return n,c.get('symlink_target'),c['stable_during_capture']
def norm(e):
 if 'norm' in e:return e['norm']
 m=e['metadata'];return {'type':m['type'],'mode':m['mode'],'uid':m['uid'],'gid':m['gid'],'flags':m.get('flags',0),'atime_ns':m['atime_ns'],'mtime_ns':m['mtime_ns'],'ctime_ns':m['ctime_ns'],'device':m['device'],'inode':m['inode'],'nlink':m['nlink'],'size_bytes':m['size_bytes'],'blocks512':m.get('blocks512'),'birthtime_ns':m.get('birthtime_ns_exact',m.get('birthtime_ns')),'acl':m.get('acl'),'xattrs':m.get('xattrs')}
def walk(root):
 found={'.':os.lstat(root).st_mode}
 def rec(p,rel):
  with os.scandir(p) as it: ents=sorted(list(it),key=lambda e:e.name)
  for e in ents:
   r=e.name if rel=='.' else rel+'/'+e.name; q=p/e.name; s=e.stat(follow_symlinks=False); found[r]=s.st_mode
   if stat.S_ISDIR(s.st_mode):rec(q,r)
 rec(root,'.');return found
def hash_file(path,expected_size):
 path=Path(os.path.abspath(path)); parts=path.parts; df=os.open(parts[0],os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW)
 try:
  for c in parts[1:-1]: nd=os.open(c,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW,dir_fd=df);os.close(df);df=nd
  name=parts[-1]; pre=os.stat(name,dir_fd=df,follow_symlinks=False); fd=os.open(name,os.O_RDONLY|os.O_NOFOLLOW,dir_fd=df)
  try:
   a=os.fstat(fd)
   if not stat.S_ISREG(a.st_mode) or a.st_dev!=pre.st_dev or a.st_ino!=pre.st_ino or a.st_size!=expected_size:return None,False
   h=hashlib.sha256();size=0
   while True:
    b=os.read(fd,1024*1024)
    if not b:break
    size+=len(b);h.update(b)
   z=os.fstat(fd);q=os.stat(name,dir_fd=df,follow_symlinks=False)
   fields=['st_dev','st_ino','st_mode','st_uid','st_gid','st_size','st_mtime_ns','st_ctime_ns']
   stable=size==expected_size and all(getattr(a,f)==getattr(z,f)==getattr(q,f) for f in fields)
   return h.hexdigest(),stable
  finally:os.close(fd)
 finally:os.close(df)
move_map={x['source']:x['destination'] for x in move['completed_moves']}; source_roots=sorted(sb); image_after=after.get(image_src,{})
source_errors=[];image_errors=[];path_errors=[];body_errors=[];metadetails=[];filedetails=[];source_count=0
fields=['type','mode','uid','gid','flags','mtime_ns','birthtime_ns','acl','xattrs','size_bytes','nlink','device','inode','blocks512']
for root in source_roots:
 dest=ROOT/move_map[root]; expmap=sb[root]; names=walk(dest); source_count+=len(names); aft=after.get(root,{})
 if set(names)!=set(expmap):path_errors.append({'scope':'source','path':root,'expected':len(expmap),'actual':len(names),'missing':sorted(set(expmap)-set(names))[:3],'extra':sorted(set(names)-set(expmap))[:3]})
 for rel,e in expmap.items():
  p=dest if rel=='.' else dest/rel
  try:g,t,stable=capture(p)
  except Exception as ex:source_errors.append({'path':root+'/'+rel,'error':type(ex).__name__});continue
  x=norm(e);post=norm(aft[rel]) if rel in aft else None;bad=[f for f in fields if g.get(f)!=x.get(f)]
  if post is None or g['ctime_ns']!=post['ctime_ns'] or (rel!='.' and g['ctime_ns']!=x['ctime_ns']):bad.append('ctime_ns')
  if g['type']=='symlink' and t!=e.get('symlink_target'):bad.append('symlink_target')
  if not stable:bad.append('unstable')
  if bad:source_errors.append({'path':root+'/'+rel,'fields':sorted(set(bad))})
  metadetails.append({'kind':'source','path':root+'/'+rel,'metadata_match':not bad})
image_names=walk(image_dest)
if set(image_names)!=set(ib):path_errors.append({'scope':'image','expected':len(ib),'actual':len(image_names),'missing':sorted(set(ib)-set(image_names))[:4],'extra':sorted(set(image_names)-set(ib))[:4]})
for rel,e in ib.items():
 p=image_dest if rel=='.' else image_dest/rel
 try:g,t,stable=capture(p)
 except Exception as ex:image_errors.append({'path':rel,'error':type(ex).__name__});continue
 x=norm(e);post=norm(image_after[rel]) if rel in image_after else None;bad=[f for f in fields if g.get(f)!=x.get(f)]
 if post is None or g['ctime_ns']!=post['ctime_ns'] or (rel!='.' and g['ctime_ns']!=x['ctime_ns']):bad.append('ctime_ns')
 if g['type']=='symlink' and t!=e.get('symlink_target'):bad.append('symlink_target')
 if g['type']=='regular_file' and g['nlink']!=1:bad.append('private_nlink')
 if not stable:bad.append('unstable')
 if bad:image_errors.append({'path':rel,'fields':sorted(set(bad))})
 metadetails.append({'kind':'image','path':rel,'metadata_match':not bad})
relocations={r['original_project_relative_path']:Path(r['deprecated_project_relative_path']) for r in ledger['relocations']};manifest_entries=core['source_entries'];bodybytes=0
for orig,e in manifest_entries.items():
 if e['metadata']['type']!='regular_file':continue
 for kind,p in [('source',ROOT/relocations[e['unit_path']]/e['local_path']),('image',image_dest/orig)]:
  digest,stable=hash_file(p,e['bytes']);bodybytes+=e['bytes'];good=digest==e['sha256'] and stable
  filedetails.append({'kind':kind,'path':orig,'bytes':e['bytes'],'sha256':digest,'expected_sha256':e['sha256'],'stable':stable,'match':good})
  if not good:body_errors.append({'kind':kind,'path':orig,'hash_match':digest==e['sha256'],'stable':stable})
originals=[not os.path.lexists(ROOT/r) for r in source_roots]
if not all(originals):path_errors.append({'scope':'original_sources','present':[r for r,x in zip(source_roots,originals) if not x]})
if os.path.lexists(ROOT/image_src):path_errors.append({'scope':'original_image_present','path':image_src})
protected=True
for key in ['protected_before_receipt','protected_after_receipt']:
 r=move[key];raw=(M/r['file']).read_bytes();protected &= len(raw)==r['bytes'] and hashlib.sha256(raw).hexdigest()==r['sha256']
for key in ['frozen_carrier_full_identity_before_after_equal','seven_original_current_contexts_and_managed_shared_controls_unchanged','heads_ready','heads_before','heads_after','no_GitAI_GC_delete_or_source_metadata_write','zero_byte_project_locks_unmoved_and_unchanged']:
 if move.get(key) is False:protected=False
pass_review=bool(move['pass'] and protected and not source_errors and not image_errors and not path_errors and not body_errors and len(filedetails)==2*sum(e['metadata']['type']=='regular_file' for e in manifest_entries.values()))
report={'schema':'balloonspace-gitai-historical-batch-independent-postmove-review/v1','batch_id':B,'completed_utc':datetime.now(timezone.utc).isoformat(),'review':'PASS' if pass_review else 'FAIL','pass':pass_review,'owner_relocation_proof_pass':move['pass'],'owner_relocation_proof_sha256':hashlib.sha256((M/'relocation-proof.json').read_bytes()).hexdigest(),'source_before_sha256':hashlib.sha256((M/'source-before.json.gz').read_bytes()).hexdigest(),'image_before_sha256':hashlib.sha256((M/'image-before.json.gz').read_bytes()).hexdigest(),'source_and_image_after_sha256':hashlib.sha256((M/'source-and-image-after.json.gz').read_bytes()).hexdigest(),'ledger_sha256':hashlib.sha256((M/'rehydration-ledger-entry.json').read_bytes()).hexdigest(),'archive_manifest_sha256':hashlib.sha256(Path(f'data/archives/gitai-current-preservation-20261014/{B}/manifest.json').read_bytes()).hexdigest(),'source_root_count':len(source_roots),'source_entry_count':source_count,'image_entry_count':len(image_names),'regular_files_hashed_each_copy':len(filedetails)//2,'logical_regular_bytes_hashed_each_copy':sum(e['bytes'] for e in manifest_entries.values() if e['metadata']['type']=='regular_file'),'source_and_image_body_bytes_hashed':bodybytes,'source_original_payloads_read':False,'opaque_content_decoded_or_printed':False,'pathset_failures':path_errors,'source_metadata_failures':source_errors,'image_metadata_failures':image_errors,'body_hash_or_stability_failures':body_errors,'all_source_inodes_and_nlinks_preserved':not source_errors,'all_image_regular_files_private_nlink1':not any('private_nlink' in x.get('fields',[]) for x in image_errors),'original_roots_absent':all(originals) and not os.path.lexists(ROOT/image_src),'protected_context_and_head_owner_receipt_pins_checked':protected}
report_path=OUT/f'{B}-postmove-review.json';md_path=OUT/f'{B}-postmove-review.md';details=OUT/f'{B}-postmove-entries.jsonl.gz'
for p in (report_path,md_path,details):
 if p.exists():raise RuntimeError('refuse overwrite '+str(p))
with gzip.open(details,'wt',encoding='utf8',compresslevel=6) as f:
 for row in metadetails+filedetails:f.write(json.dumps(row,sort_keys=True,separators=(',',':'))+'\n')
report['entry_detail_file']=details.name;report['entry_detail_sha256']=hashlib.sha256(details.read_bytes()).hexdigest();report_path.write_text(json.dumps(report,indent=2,sort_keys=True)+'\n')
md_path.write_text(f"# {B} independent post-move review\n\n**{'PASS' if pass_review else 'FAIL'}** — {report['completed_utc']}\n\nVerified exact source and image pathsets, complete no-follow metadata and inode relationships, source/image body hashes against the frozen archive manifest, original-name absence and protected-context receipt pins. Opaque content was hashed only, never decoded. The review covers {len(source_roots)} source roots, {source_count} source entries, {len(image_names)} image entries, {report['regular_files_hashed_each_copy']} regular files per copy and {report['logical_regular_bytes_hashed_each_copy']} logical bytes per copy. Details: `{report_path.name}` and `{details.name}`.\n")
print(json.dumps({'batch':B,'pass':pass_review,'source_entries':source_count,'image_entries':len(image_names),'files_each':report['regular_files_hashed_each_copy'],'bytes_each':report['logical_regular_bytes_hashed_each_copy'],'path_failures':len(path_errors),'source_metadata_failures':len(source_errors),'image_metadata_failures':len(image_errors),'body_failures':len(body_errors),'report':str(report_path)},indent=2))
if not pass_review:raise SystemExit(3)
