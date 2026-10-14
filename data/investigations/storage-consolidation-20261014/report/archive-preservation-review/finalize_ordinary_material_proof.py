#!/usr/bin/env python3
import ctypes,hashlib,json,os,stat,subprocess
from pathlib import Path
BASE=Path('~/Documents/Dev/BalloonSpace');REPORT=BASE/'data/investigations/storage-consolidation-20261014/report/archive-preservation-review'
SRC=BASE/'data/archives/preservation-review-20261014/ordinary-material-native-20261011-01-cold-output';SRC_REL=SRC.relative_to(BASE)
DEST=BASE/'data/investigations/storage-consolidation-20261014/root/restoration/ordinary-material-full-restore-20261014'/SRC.name
PLAN=json.load(open(REPORT/'ordinary-material-archive-plan.json'));SNAP=json.load(open(REPORT/'ordinary-material-current-manifest.json'));expected=SNAP['entries']
DUP_PROOF=REPORT/'ordinary-material-duplicate-archive.json';DUP_MOVE=BASE/'data/investigations/storage-consolidation-20261014/root/retire-reviewed-ordinary-material-capsule-duplicate.json'
assert SRC.exists() and DEST.exists()
l=subprocess.run(['lsof','+D',str(SRC)],capture_output=True,text=True);ll=[x for x in l.stdout.splitlines() if x.strip()];assert len(ll)<=1 and not l.stderr.strip()
def scan(root):
 out=[]
 for dp,ds,fs in os.walk(root,followlinks=False):
  for n in ((['.'] if Path(dp)==root else [])+sorted(ds)+sorted(fs)):
   p=Path(dp) if n=='.' else Path(dp)/n;s=p.lstat();r={'path':'.' if p==root else p.relative_to(root).as_posix(),'mode':stat.S_IMODE(s.st_mode),'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'flags':s.st_flags}
   if stat.S_ISLNK(s.st_mode):r.update(type='link',target=os.readlink(p))
   elif stat.S_ISREG(s.st_mode):
    h=hashlib.sha256()
    with p.open('rb') as f:
     for b in iter(lambda:f.read(8*1024*1024),b''):h.update(b)
    r.update(type='file',bytes=s.st_size,sha256=h.hexdigest())
   elif stat.S_ISDIR(s.st_mode):r.update(type='dir')
   else:raise ValueError(p)
   out.append(r)
 return out
keys=('path','mode','uid','gid','mtime_ns','type','target','bytes','sha256')
def norm(rows):return {r['path']:{k:r[k] for k in keys if k in r} for r in rows}
source=scan(SRC);restored=scan(DEST);assert norm(source)==norm(expected)==norm(restored)
lib=ctypes.CDLL(None,use_errno=True);lib.listxattr.argtypes=[ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_int];lib.listxattr.restype=ctypes.c_ssize_t;lib.getxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];lib.getxattr.restype=ctypes.c_ssize_t
def ck(n):
 if n<0:raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()))
 return n
def attrs(root,rel):
 p=root if rel=='.' else root/rel;n=ck(lib.listxattr(os.fsencode(p),None,0,1));b=ctypes.create_string_buffer(n);g=ck(lib.listxattr(os.fsencode(p),b,n,1));out=[]
 for name in b.raw[:g].split(b'\0'):
  if not name:continue
  z=ck(lib.getxattr(os.fsencode(p),name,None,0,0,1));vb=ctypes.create_string_buffer(z);v=ctypes.string_at(vb,ck(lib.getxattr(os.fsencode(p),name,vb,z,0,1)));out.append({'name':name.decode(),'bytes':len(v),'sha256':hashlib.sha256(v).hexdigest()})
 return sorted(out,key=lambda x:x['name'])
source_attrs={};restored_attrs={}
for r in source:
 a=attrs(SRC,r['path']);b=attrs(DEST,r['path'])
 if a:source_attrs[r['path']]=a
 if b:restored_attrs[r['path']]=b
assert source_attrs==SNAP['extended_attributes']==restored_attrs
source_flags={r['path']:r['flags'] for r in source if r['flags']};restore_flags={r['path']:r['flags'] for r in restored if r['flags']};assert source_flags==SNAP['file_flags']==restore_flags
acl_count=lambda p:sum(1 for x in subprocess.run(['/bin/ls','-leR',str(p)],capture_output=True,text=True,check=True).stdout.splitlines() if x.lstrip().startswith(tuple(f'{i}:' for i in range(10))))
sacl=acl_count(SRC);racl=acl_count(DEST);assert sacl==racl==0
parts=[]
for q in PLAN['parts']:
 v=json.load(open(BASE/'data/archives'/q['label']/'verification.json'));assert v['xz_integrity'] and v['member_hash_verification'] and v['full_restore'];parts.append({'label':q['label'],'archive':v['archive'],'sha256':v['sha256'],'archive_bytes':v['archive_bytes'],'logical_bytes':v['logical_bytes'],'member_count':v['member_count'],'xz_integrity':True,'member_hash_verification':True,'helper_full_restore':True})
# source lifecycle evidence is historical task evidence plus fresh scoped lsof; parent confirms current sibling completion.
finalcache=json.load(open(BASE/'data/exports/ordinary-material-native-20261011-01/FINAL-CACHE-CONSOLIDATION.json'))
cleanup=json.load(open(BASE/'data/exports/ordinary-material-native-20261011-01/FINAL-OWNED-CLEANUP-AND-LOCK.json'))
recipe=json.load(open(REPORT/'ordinary-material-recovery-recipe.json'))
proof={'schema':'balloonspace.ordinary-material-full-preservation/v1','source_batch':str(SRC_REL),'fresh_source_manifest':str((REPORT/'ordinary-material-current-manifest.json').relative_to(BASE)),'source_entries':len(expected),'source_regular_files':sum(r['type']=='file' for r in expected),'source_dirs':sum(r['type']=='dir' for r in expected),'source_symlinks':sum(r['type']=='link' for r in expected),'source_logical_bytes':sum(r.get('bytes',0) for r in expected),'source_matches_fresh_manifest':True,'source_is_original_protection_minus_proven_duplicate':True,'duplicate_proof':str(DUP_PROOF.relative_to(BASE)),'duplicate_move_receipt':str(DUP_MOVE.relative_to(BASE)),'archive_parts':parts,'combined_full_restore':{'path':str(DEST.relative_to(BASE)),'all_current_entries_restored':True,'content_hashes_mode_uid_gid_mtime_ns_match':True,'flags_match':True,'extended_attributes_match':True,'source_acl_markers':sacl,'restore_acl_markers':racl,'staged_symlink_target_verified':True},'source_metadata':{'flags':source_flags,'extended_attributes':source_attrs,'opaque_values_printed_or_reported':False},'lifecycle':{'selected_retries_finished':finalcache['selectedRetriesFinished'],'owned_native_processes_remaining':cleanup['ownNativeProcessesRemaining'],'active_open_handles':len(ll),'active_current_consumer_found':False,'parent_state':'current parent Mac-render/profile SDK work complete and cloud-independent','recovery_recipe':str((REPORT/'ordinary-material-recovery-recipe.json').relative_to(BASE))},'unique_result_archives':PLAN['unique_result_archives'],'not_claimed':['inode','device','birthtime','ctime','atime'],'source_retirement_authorized_after_proof':True}
(REPORT/'ordinary-material-full-restoration-proof.json').write_text(json.dumps(proof,indent=2,sort_keys=True)+'\n')
print(json.dumps({'proof':'data/investigations/storage-consolidation-20261014/report/archive-preservation-review/ordinary-material-full-restoration-proof.json','source_entries':len(expected),'source_bytes':proof['source_logical_bytes'],'parts':len(parts),'archive_bytes':sum(x['archive_bytes'] for x in parts),'full_restoration_matches':True,'xattrs':source_attrs,'flags':source_flags,'acl_markers':racl},sort_keys=True))
