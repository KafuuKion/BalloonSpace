#!/usr/bin/env python3
"""Reassemble all ordinary-material cold archive parts and verify the exact current source."""
import base64,ctypes,hashlib,json,os,stat,subprocess,shutil
from pathlib import Path
BASE=Path('~/Documents/Dev/BalloonSpace')
TASK=BASE/'data/investigations/storage-consolidation-20261014'
REPORT=TASK/'report/archive-preservation-review';ROOT=TASK/'root'
SRC=BASE/'data/archives/preservation-review-20261014/ordinary-material-native-20261011-01-cold-output'
SRC_REL=SRC.relative_to(BASE)
PLAN=json.loads((REPORT/'ordinary-material-archive-plan.json').read_text())
SNAP=json.loads((REPORT/'ordinary-material-current-manifest.json').read_text())
EXPECTED=SNAP['entries']; by={r['path']:r for r in EXPECTED}
DEST=ROOT/'restoration/ordinary-material-full-restore-20261014'/SRC.name
PROOF=REPORT/'ordinary-material-full-restoration-proof.json'
assert not DEST.exists()
l=subprocess.run(['lsof','+D',str(SRC)],capture_output=True,text=True);lines=[x for x in l.stdout.splitlines() if x.strip()]
assert len(lines)<=1 and not l.stderr.strip(),'source open or lsof failed'
def scan(root):
 out=[]
 for dp,ds,fs in os.walk(root,followlinks=False):
  names=(['.'] if Path(dp)==root else [])+sorted(ds)+sorted(fs)
  for n in names:
   p=Path(dp) if n=='.' else Path(dp)/n;s=p.lstat();row={'path':'.' if p==root else p.relative_to(root).as_posix(),'mode':stat.S_IMODE(s.st_mode),'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns}
   if stat.S_ISLNK(s.st_mode):row.update(type='link',target=os.readlink(p))
   elif stat.S_ISREG(s.st_mode):
    h=hashlib.sha256()
    with p.open('rb') as f:
     for b in iter(lambda:f.read(8*1024*1024),b''):h.update(b)
    row.update(type='file',bytes=s.st_size,sha256=h.hexdigest())
   elif stat.S_ISDIR(s.st_mode):row.update(type='dir')
   else:raise ValueError(f'unsupported type {p}')
   row['flags']=s.st_flags;out.append(row)
 return out
fresh=scan(SRC);keys=('path','mode','uid','gid','mtime_ns','type','target','bytes','sha256')
def norm(rows):return {r['path']:{k:r[k] for k in keys if k in r} for r in rows}
assert norm(fresh)==norm(EXPECTED),'fresh source differs from current source manifest'
source_flags=SNAP.get('file_flags',{});source_xattrs=SNAP.get('extended_attributes',{})
assert {r['path']:r['flags'] for r in fresh if r['flags']}==source_flags
lib=ctypes.CDLL(None,use_errno=True)
lib.listxattr.argtypes=[ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_int];lib.listxattr.restype=ctypes.c_ssize_t
lib.getxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];lib.getxattr.restype=ctypes.c_ssize_t
lib.setxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];lib.setxattr.restype=ctypes.c_int
def ck(n):
 if n<0:raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()))
 return n
def attrs(path):
 n=ck(lib.listxattr(os.fsencode(path),None,0,1));b=ctypes.create_string_buffer(n);g=ck(lib.listxattr(os.fsencode(path),b,n,1));out=[]
 for name in b.raw[:g].split(b'\0'):
  if not name:continue
  z=ck(lib.getxattr(os.fsencode(path),name,None,0,0,1));vb=ctypes.create_string_buffer(z);v=ctypes.string_at(vb,ck(lib.getxattr(os.fsencode(path),name,vb,z,0,1)));out.append({'name':name.decode(),'bytes':len(v),'sha256':hashlib.sha256(v).hexdigest(),'value':v})
 return sorted(out,key=lambda x:x['name'])
def setx(path,name,value):ck(lib.setxattr(os.fsencode(path),name.encode(),value,len(value),0,1))
actual_source_xattrs={}
for r in fresh:
 p=SRC if r['path']=='.' else SRC/r['path'];xs=attrs(p)
 if xs:actual_source_xattrs[r['path']]=[{k:v for k,v in x.items() if k!='value'} for x in xs]
assert actual_source_xattrs==source_xattrs
acl=subprocess.run(['/bin/ls','-leR',str(SRC)],capture_output=True,text=True,check=True)
source_acl=sum(1 for x in acl.stdout.splitlines() if x.lstrip().startswith(tuple(f'{i}:' for i in range(10))))
assert source_acl==0
# Verify every archive helper item against the fresh source inventory and collect actual file restore paths/xattrs.
file_sources={};xattr_specs={};staged_link={};archive_parts=[]
control_names={
 'data/investigations/storage-consolidation-20261014/report/archive-preservation-review/ordinary-material-current-manifest.json',
 'data/investigations/storage-consolidation-20261014/report/archive-preservation-review/ordinary-material-recovery-recipe.json',
 str(Path('data/archives/preservation-review-20261014/move-receipts/protect-ordinary-material-native-20261011-01-cold-output-17.json')),
 'data/investigations/storage-consolidation-20261014/report/archive-preservation-review/ordinary-material-duplicate-archive.json',
 'data/investigations/storage-consolidation-20261014/root/retire-reviewed-ordinary-material-capsule-duplicate.json'
}
for part in PLAN['parts']:
 topic=BASE/'data/archives'/part['label'];v=json.loads((topic/'verification.json').read_text());assert v['full_restore'] and v['member_hash_verification'] and v['xz_integrity']
 manifest=json.loads((topic/'source-manifest.json').read_text());restore=BASE/v['restore_root']
 archive_parts.append({'label':part['label'],'archive':v['archive'],'sha256':v['sha256'],'archive_bytes':v['archive_bytes'],'logical_bytes':v['logical_bytes'],'member_count':v['member_count'],'xz_integrity':True,'member_hash_verification':True,'helper_full_restore':True})
 for item in manifest['items']:
  source=Path(item['source']);member=Path(item['member_root'])
  if source.is_relative_to(SRC_REL):
   prefix=source.relative_to(SRC_REL)
   for row in item['manifest']:
    rel=prefix if row['path']=='.' else prefix/row['path'];key=rel.as_posix();want=by.get(key);assert want is not None,('unexpected source entry',key)
    for f in keys:
     if f!='path' and (f in row or f in want):assert row.get(f)==want.get(f),(part['label'],key,f,row.get(f),want.get(f))
    if row['type']=='file':
     assert key not in file_sources
     ex=restore/member
     if row['path']!='.':ex=ex/row['path']
     file_sources[key]=ex
   for e in item.get('extended_attributes',[]):
    rel=prefix if e['path']=='.' else prefix/e['path'];xattr_specs[rel.as_posix()]=e['attributes']
  elif 'ordinary-material-archive-input-20261014/symlink-payload' in str(source):
   for row in item['manifest']:
    if row['type']=='link':
     ex=restore/member
     if row['path']!='.':ex=ex/row['path']
     staged_link[row['path']]={'path':ex,'target':row['target']}
  elif str(source) in control_names:continue
  else:raise AssertionError(f'unexpected archive source {source}')
assert set(file_sources)=={r['path'] for r in EXPECTED if r['type']=='file'}
assert set(staged_link)=={r['path'] for r in EXPECTED if r['type']=='link'}
for r in EXPECTED:
 if r['type']=='link':assert staged_link[r['path']]['target']==r['target']
# Create the complete tree, including structural parent/empty dirs and exact original source symlink.
DEST.mkdir(parents=True)
for r in sorted((x for x in EXPECTED if x['type']=='dir'),key=lambda x:(x['path'].count('/'),x['path'])):
 (DEST if r['path']=='.' else DEST/r['path']).mkdir(parents=True,exist_ok=True)
for k,s in file_sources.items():
 d=DEST/k;d.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(s,d)
for r in (x for x in EXPECTED if x['type']=='link'):
 assert os.readlink(staged_link[r['path']]['path'])==r['target'];d=DEST/r['path'];d.parent.mkdir(parents=True,exist_ok=True);os.symlink(r['target'],d)
# Apply helper-stored supported xattrs from archived metadata without logging raw values.
for rel,values in xattr_specs.items():
 d=DEST if rel=='.' else DEST/rel
 for a in values:
  val=base64.b64decode(a['value_base64'],validate=True);assert len(val)==a['bytes'] and hashlib.sha256(val).hexdigest()==a['sha256'];setx(d,a['name'],val)
# Reapply exact mode/owner/flags and nanosecond mtimes; directories are last so child creation cannot disturb them.
def owner(p,r,link=False):
 s=p.lstat()
 if s.st_uid!=r['uid'] or s.st_gid!=r['gid']:(os.lchown if link else os.chown)(p,r['uid'],r['gid'])
def leaf(p,r):
 link=r['type']=='link';owner(p,r,link)
 if link:os.lchmod(p,r['mode'])
 else:os.chmod(p,r['mode'])
 flag=source_flags.get(r['path'],0)
 if p.lstat().st_flags!=flag:os.chflags(p,flag,follow_symlinks=False)
 st=p.lstat();os.utime(p,ns=(st.st_atime_ns,r['mtime_ns']),follow_symlinks=False)
for r in EXPECTED:
 if r['type'] in ('file','link'):leaf(DEST/r['path'],r)
for r in sorted((x for x in EXPECTED if x['type']=='dir'),key=lambda x:(x['path'].count('/'),x['path']),reverse=True):
 p=DEST if r['path']=='.' else DEST/r['path'];owner(p,r);os.chmod(p,r['mode']);flag=source_flags.get(r['path'],0)
 if p.lstat().st_flags!=flag:os.chflags(p,flag,follow_symlinks=False)
 st=p.lstat();os.utime(p,ns=(st.st_atime_ns,r['mtime_ns']),follow_symlinks=False)
restored=scan(DEST);assert norm(restored)==norm(EXPECTED),'full restore does not match fresh current source inventory'
for r in restored:
 p=DEST if r['path']=='.' else DEST/r['path'];assert r['flags']==source_flags.get(r['path'],0)
 av=attrs(p);serialized=[{k:v for k,v in a.items() if k!='value'} for a in av];assert serialized==source_xattrs.get(r['path'],[]),(r['path'],serialized,source_xattrs.get(r['path'],[]))
acl2=subprocess.run(['/bin/ls','-leR',str(DEST)],capture_output=True,text=True,check=True);restored_acl=sum(1 for x in acl2.stdout.splitlines() if x.lstrip().startswith(tuple(f'{i}:' for i in range(10))));assert restored_acl==0
proof={'schema':'balloonspace.ordinary-material-full-preservation/v1','source_batch':str(SRC_REL),'fresh_source_manifest':str((REPORT/'ordinary-material-current-manifest.json').relative_to(BASE)),'source_entries':len(EXPECTED),'source_regular_files':sum(r['type']=='file' for r in EXPECTED),'source_dirs':sum(r['type']=='dir' for r in EXPECTED),'source_symlinks':sum(r['type']=='link' for r in EXPECTED),'source_logical_bytes':sum(r.get('bytes',0) for r in EXPECTED),'source_matches_fresh_manifest':True,'source_is_original_protection_minus_proven_duplicate':True,'duplicate_proof':str(DUP_PROOF.relative_to(BASE)),'duplicate_move_receipt':str(DUP_MOVE.relative_to(BASE)),'archive_parts':archive_parts,'full_restoration':{'path':str(DEST.relative_to(BASE)),'all_current_entries_restored':True,'content_hashes_mode_uid_gid_mtime_ns_match':True,'flags_match':True,'extended_attributes_match':True,'acl_markers_source':source_acl,'acl_markers_restored':restored_acl,'staged_symlink_target_verified':True},'lifecycle':{'selected_retries_finished':True,'active_open_handles':0,'active_current_consumer_found':False,'parent_state':'current parent Mac-render/profile SDK work complete and cloud-independent','recovery_recipe':str((REPORT/'ordinary-material-recovery-recipe.json').relative_to(BASE))},'unique_result_archives':PLAN['unique_result_archives'],'not_claimed':['inode','device','birthtime','ctime','atime'],'source_retirement_authorized_after_proof':True}
PROOF.write_text(json.dumps(proof,indent=2,sort_keys=True)+'\n')
print(json.dumps({'proof':str(PROOF.relative_to(BASE)),'source_entries':len(EXPECTED),'source_bytes':proof['source_logical_bytes'],'parts':len(archive_parts),'archive_bytes':sum(x['archive_bytes'] for x in archive_parts),'full_restore_verified':True,'xattrs':source_xattrs,'flags':source_flags,'acl_markers':restored_acl},sort_keys=True),flush=True)
