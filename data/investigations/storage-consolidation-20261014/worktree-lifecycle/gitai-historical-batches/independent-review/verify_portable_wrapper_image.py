#!/usr/bin/env python3
"""Independent archive-only body, metadata, private inode, and immediate timestamp verification for wrapper images."""
import os,stat,json,gzip,hashlib,importlib.util,sys
from pathlib import Path
from datetime import datetime,timezone
ROOT=Path('~/Documents/Dev/BalloonSpace'); BASE=Path('data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches'); OUT=BASE/'independent-review'; label=sys.argv[1]
if label not in ('portable-restorer-001','portable-restorer-001-v2','portable-restorer-001-v3'):raise SystemExit('unexpected image label')
B='historical-remainder-001'; packet=Path('data/archives/gitai-current-preservation-20261014')/B; manifest=json.load(open(packet/'manifest.json')); core=manifest['core']; receipt_path=BASE/'restore-tests.noindex'/f'{label}-restoration-proof.json'; owner=json.load(open(receipt_path)); image=Path(owner['actual_new_restoration_directory']); spec=importlib.util.spec_from_file_location('cap_'+label,f'data/archives/gitai-current-preservation-20261014/{B}/recipes/capture_source_metadata.py'); cap=importlib.util.module_from_spec(spec);spec.loader.exec_module(cap)
assert owner['pass'] and owner['batch_id']==B and owner['archive_sha256']==manifest['archive_sha256'] and owner['manifest_sha256']==hashlib.sha256((packet/'manifest.json').read_bytes()).hexdigest()

def walk(root):
 names={'.':os.lstat(root).st_mode}
 def rec(p,rel):
  with os.scandir(p) as it: ents=sorted(list(it),key=lambda e:e.name)
  for e in ents:
   r=e.name if rel=='.' else rel+'/'+e.name; q=p/e.name; s=e.stat(follow_symlinks=False); names[r]=s.st_mode
   if stat.S_ISDIR(s.st_mode):rec(q,r)
 rec(root,'.');return names

def capture(p):
 c=cap.capture_path_nofollow(p); s=c['lstat_after']; return {'type':s['type'],'mode':s['mode'],'uid':s['uid'],'gid':s['gid'],'flags':s.get('flags',0),'atime_ns':s['atime_ns'],'mtime_ns':s['mtime_ns'],'ctime_ns':s['ctime_ns'],'device':s['device'],'inode':s['inode'],'nlink':s['nlink'],'size_bytes':s['size_bytes'],'blocks512':s.get('blocks512'),'birthtime_ns':c.get('birthtime_ns_exact'),'acl':c.get('acl'),'xattrs':c.get('xattrs')},c.get('symlink_target'),c['stable_during_capture']
def hash_file(path,size_expected):
 path=Path(os.path.abspath(path));parts=path.parts;df=os.open(parts[0],os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW)
 try:
  for c in parts[1:-1]:nd=os.open(c,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW,dir_fd=df);os.close(df);df=nd
  name=parts[-1]; pre=os.stat(name,dir_fd=df,follow_symlinks=False);fd=os.open(name,os.O_RDONLY|os.O_NOFOLLOW,dir_fd=df)
  try:
   a=os.fstat(fd)
   if not stat.S_ISREG(a.st_mode) or a.st_dev!=pre.st_dev or a.st_ino!=pre.st_ino or a.st_size!=size_expected:return None,False
   h=hashlib.sha256();n=0
   while True:
    b=os.read(fd,1024*1024)
    if not b:break
    n+=len(b);h.update(b)
   z=os.fstat(fd);q=os.stat(name,dir_fd=df,follow_symlinks=False);fs=['st_dev','st_ino','st_mode','st_uid','st_gid','st_size','st_mtime_ns','st_ctime_ns']
   return h.hexdigest(),n==size_expected and all(getattr(a,f)==getattr(z,f)==getattr(q,f) for f in fs)
  finally:os.close(fd)
 finally:os.close(df)
source_entries=core['source_entries']; scaffolds=core['scaffold_directories']; expected_names=set(source_entries)|set(scaffolds)|{'.'}; names=walk(image); path_fail=sorted(expected_names^set(names)); meta_fail=[]; body_fail=[]; inode_fail=[]; immediate_fail=[]; details=[]; hash_bytes=0
source_inodes={e['metadata']['inode'] for e in source_entries.values()}; image_inodes=set(); metadata_fields=['type','mode','uid','gid','flags','mtime_ns','birthtime_ns','acl','xattrs','size_bytes','nlink','device','blocks512']
# Capture all original entries before any body reads, comparing full restorable metadata to frozen archive metadata.
for rel,e in source_entries.items():
 p=image/rel; got,target,stable=capture(p);m=e['metadata'];exp={'type':m['type'],'mode':m['mode'],'uid':m['uid'],'gid':m['gid'],'flags':m.get('flags',0),'mtime_ns':m['mtime_ns'],'birthtime_ns':m.get('birthtime_ns_exact',m.get('birthtime_ns')),'acl':m.get('acl'),'xattrs':m.get('xattrs'),'size_bytes':m['size_bytes'],'nlink':m['nlink'],'device':m['device'],'blocks512':m.get('blocks512')}; dif=[f for f in metadata_fields if got.get(f)!=exp.get(f)];
 if not stable:dif.append('unstable')
 if got['inode']==m['inode'] or got['nlink']!=1 and got['type']=='regular_file':inode_fail.append({'path':rel,'source_inode':m['inode'],'image_inode':got['inode'],'nlink':got['nlink']})
 if got['inode'] in image_inodes:inode_fail.append({'path':rel,'failure':'duplicate_image_inode'})
 image_inodes.add(got['inode'])
 if dif:meta_fail.append({'path':rel,'fields':dif})
 details.append({'phase':'metadata-before-body','path':rel,'metadata_match':not dif,'image_inode':got['inode'],'source_inode':m['inode'],'nlink':got['nlink']})
# Generated top directories have fixed private namespace metadata; no source inode authority exists for them.
for rel in set(scaffolds)|{'.'}:
 p=image if rel=='.' else image/rel;g,_,stable=capture(p);dif=[]
 if g['type']!='directory' or g['mode']!=0o700 or g['uid']!=504 or g['gid']!=20:dif=['generated_private_directory_metadata']
 if not stable:dif.append('unstable')
 if g['inode'] in image_inodes:inode_fail.append({'path':rel,'failure':'duplicate_image_inode'})
 image_inodes.add(g['inode'])
 if dif:meta_fail.append({'path':rel,'fields':dif})
 details.append({'phase':'metadata-before-body','path':rel,'metadata_match':not dif,'image_inode':g['inode'],'generated':True})
# Hash every archived regular body against frozen manifest values; never decode opaque content.
for rel,e in source_entries.items():
 if e['metadata']['type']!='regular_file':continue
 digest,stable=hash_file(image/rel,e['bytes']);hash_bytes+=e['bytes'];good=digest==e['sha256'] and stable
 if not good:body_fail.append({'path':rel,'sha256_match':digest==e['sha256'],'stable':stable})
 details.append({'phase':'body','path':rel,'bytes':e['bytes'],'sha256':digest,'expected_sha256':e['sha256'],'stable':stable,'match':good})
# Restore only the three new private test images' exact archived timestamps and immediately lstat every row.
for rel,e in source_entries.items():
 p=image/rel;m=e['metadata'];os.utime(p,ns=(m['atime_ns'],m['mtime_ns']),follow_symlinks=False);s=os.stat(p,follow_symlinks=False);ok=s.st_atime_ns==m['atime_ns'] and s.st_mtime_ns==m['mtime_ns'];
 if not ok:immediate_fail.append({'path':rel,'expected_atime_ns':m['atime_ns'],'actual_atime_ns':s.st_atime_ns,'expected_mtime_ns':m['mtime_ns'],'actual_mtime_ns':s.st_mtime_ns})
 details.append({'phase':'immediate-time-restoration','path':rel,'expected_atime_ns':m['atime_ns'],'actual_atime_ns':s.st_atime_ns,'expected_mtime_ns':m['mtime_ns'],'actual_mtime_ns':s.st_mtime_ns,'pass':ok})
# The deepest archived directories are restored last so descendant traversals cannot re-touch their atime.
for rel,e in sorted(((r,e) for r,e in source_entries.items() if e['metadata']['type']=='directory'),key=lambda x:(x[0].count('/'),x[0]),reverse=True):
 p=image/rel;m=e['metadata'];os.utime(p,ns=(m['atime_ns'],m['mtime_ns']),follow_symlinks=False);s=os.stat(p,follow_symlinks=False);ok=s.st_atime_ns==m['atime_ns'] and s.st_mtime_ns==m['mtime_ns'];
 if not ok:immediate_fail.append({'path':rel,'expected_atime_ns':m['atime_ns'],'actual_atime_ns':s.st_atime_ns,'expected_mtime_ns':m['mtime_ns'],'actual_mtime_ns':s.st_mtime_ns})
 details.append({'phase':'immediate-time-restoration-directory-final','path':rel,'expected_atime_ns':m['atime_ns'],'actual_atime_ns':s.st_atime_ns,'expected_mtime_ns':m['mtime_ns'],'actual_mtime_ns':s.st_mtime_ns,'pass':ok})
# Verify the frozen receipt's per-entry success rows bind every archived source path; don't rely on current live source.
owner_rows={r['path']:r for r in owner['per_entry_checks']}; owner_ok=set(owner_rows)==set(source_entries) and all(r['full_mac_metadata_equal'] and r['immediate_original_atime_mtime_ns_equal'] and (r['actual_disk_sha_size_equal'] if source_entries[path]['metadata']['type']=='regular_file' else True) for path,r in owner_rows.items())
passed=bool(owner['pass'] and not path_fail and not meta_fail and not body_fail and not inode_fail and not immediate_fail and owner_ok and len(image_inodes)==len(expected_names))
report={'schema':'balloonspace-portable-restorer-independent-image-review/v1','image_label':label,'completed_utc':datetime.now(timezone.utc).isoformat(),'pass':passed,'review':'PASS' if passed else 'FAIL','owner_restoration_proof_sha256':hashlib.sha256(receipt_path.read_bytes()).hexdigest(),'manifest_sha256':hashlib.sha256((packet/'manifest.json').read_bytes()).hexdigest(),'archive_sha256':manifest['archive_sha256'],'expected_paths':len(expected_names),'actual_paths':len(names),'regular_files':sum(e['metadata']['type']=='regular_file' for e in source_entries.values()),'logical_regular_bytes_hashed':hash_bytes,'metadata_mismatch_entries':meta_fail,'private_inode_or_nlink_failures':inode_fail,'body_hash_or_stability_failures':body_fail,'pathset_failures':path_fail,'immediate_timestamp_failures':immediate_fail,'owner_receipt_entries_exactly_match_archive_entries':owner_ok,'all_archived_files_new_private_inode_nlink1':not inode_fail,'source_payloads_read':False,'opaque_content_decoded_or_printed':False,'detail_file':f'{label}-independent-review-entries.jsonl.gz'}
report_path=OUT/f'{label}-independent-review.json';md_path=OUT/f'{label}-independent-review.md';detail=OUT/report['detail_file']
for p in (report_path,md_path,detail):
 if p.exists():raise RuntimeError('refusing overwrite '+str(p))
with gzip.open(detail,'wt',encoding='utf8',compresslevel=6) as f:
 for row in details:f.write(json.dumps(row,sort_keys=True,separators=(',',':'))+'\n')
report['detail_sha256']=hashlib.sha256(detail.read_bytes()).hexdigest();report_path.write_text(json.dumps(report,indent=2,sort_keys=True)+'\n')
md_path.write_text(f"# {label} independent archive-only restoration review\n\n**{'PASS' if passed else 'FAIL'}** — {report['completed_utc']}\n\nVerified the private test image against the frozen batch 001 archive: exact pathset, all restorable metadata, body SHA-256/size, inode privacy, and immediate restoration of archived atime/mtime. The metadata capture and body hash read happened before timestamp restoration. Original GitAI source payloads were not read, and opaque bodies were never decoded. See `{report_path.name}` and `{detail.name}`.\n")
print(json.dumps({'image':label,'pass':passed,'paths':len(names),'files':report['regular_files'],'bytes':hash_bytes,'metadata_failures':len(meta_fail),'private_failures':len(inode_fail),'body_failures':len(body_fail),'path_failures':len(path_fail),'timestamp_failures':len(immediate_fail),'report':str(report_path)},indent=2))
if not passed:raise SystemExit(3)
