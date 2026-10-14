#!/usr/bin/env python3
"""Reusable no-content metadata restoration helpers; test writes are fixture-only."""
from __future__ import annotations
import base64,ctypes,errno,gzip,hashlib,json,os,stat,struct,sys
from pathlib import Path
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
import capture_source_metadata as cap
ROOT=Path('~/Documents/Dev/BalloonSpace')
FIX=ROOT/'data/archives/worktree-conservation-20261014/capability-fixtures/file-metadata-roundtrip'
LIB=cap.LIB
LIB.fsetxattr.argtypes=[ctypes.c_int,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];LIB.fsetxattr.restype=ctypes.c_int
LIB.fremovexattr.argtypes=[ctypes.c_int,ctypes.c_char_p,ctypes.c_int];LIB.fremovexattr.restype=ctypes.c_int
LIB.fchflags.argtypes=[ctypes.c_int,ctypes.c_uint32];LIB.fchflags.restype=ctypes.c_int
LIB.acl_from_text.argtypes=[ctypes.c_char_p];LIB.acl_from_text.restype=ctypes.c_void_p
LIB.acl_set_fd_np.argtypes=[ctypes.c_int,ctypes.c_void_p,ctypes.c_int];LIB.acl_set_fd_np.restype=ctypes.c_int
LIB.acl_delete_fd_np.argtypes=[ctypes.c_int,ctypes.c_int];LIB.acl_delete_fd_np.restype=ctypes.c_int
LIB.acl_set_link_np.argtypes=[ctypes.c_char_p,ctypes.c_void_p,ctypes.c_int];LIB.acl_set_link_np.restype=ctypes.c_int
LIB.acl_delete_link_np.argtypes=[ctypes.c_char_p,ctypes.c_int];LIB.acl_delete_link_np.restype=ctypes.c_int
LIB.setxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];LIB.setxattr.restype=ctypes.c_int
LIB.removexattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_int];LIB.removexattr.restype=ctypes.c_int
LIB.setattrlistat.argtypes=[ctypes.c_int,ctypes.c_char_p,ctypes.POINTER(cap.AttrList),ctypes.c_void_p,ctypes.c_size_t,ctypes.c_ulong];LIB.setattrlistat.restype=ctypes.c_int
class Timespec(ctypes.Structure): _fields_=[('tv_sec',ctypes.c_long),('tv_nsec',ctypes.c_long)]
class Timeval2(ctypes.Structure): _fields_=[('atime',Timespec),('mtime',Timespec)]
LIB.utimensat.argtypes=[ctypes.c_int,ctypes.c_char_p,ctypes.POINTER(Timespec),ctypes.c_int];LIB.utimensat.restype=ctypes.c_int
LIB.lchmod.argtypes=[ctypes.c_char_p,ctypes.c_uint32];LIB.lchmod.restype=ctypes.c_int
AT_SYMLINK_NOFOLLOW=0x20
O_SYMLINK=getattr(os,'O_SYMLINK',0x00200000)
ACL_TYPE_EXTENDED=0x100

def err(result,name):
 if result<0: raise OSError(ctypes.get_errno(),name)
def b64(s):return base64.b64decode(s,validate=True)
def _meta(row):
 m=row.get('current_lstat_after') or row.get('current_lstat_before') or row.get('lstat_after') or row.get('lstat') or row.get('source_after_lstat') or row
 birth=next((row.get(k) for k in ('birthtime_ns_exact_fd','birthtime_ns_exact_nofollow','birthtime_ns_exact','birthtime_ns') if row.get(k) is not None),None)
 return m,birth,row.get('acl'),row.get('xattrs') or []
def _set_birth_fd(fd,value):
 attrs=cap.AttrList(5,0,0x200,0,0,0,0);data=ctypes.create_string_buffer(struct.pack('=qq',value//10**9,value%10**9),16)
 err(LIB.fsetattrlist(fd,ctypes.byref(attrs),data,16,0),'fsetattrlist birthtime')
def _set_acl_fd(fd,acl,blockers):
 if not acl or not acl.get('present'):
  if LIB.acl_delete_fd_np(fd,ACL_TYPE_EXTENDED)<0 and ctypes.get_errno() not in (errno.ENOENT,errno.EINVAL,errno.ENOTSUP): blockers.append({'field':'acl','errno':ctypes.get_errno(),'reason':'could not remove extra extended ACL'})
  return
 raw=b64(acl['text_base64']) if acl.get('text_base64') else acl.get('text','').encode()
 ptr=LIB.acl_from_text(raw+b'\0')
 if not ptr: blockers.append({'field':'acl','errno':ctypes.get_errno(),'reason':'acl_from_text failed'});return
 try:
  if LIB.acl_set_fd_np(fd,ptr,ACL_TYPE_EXTENDED)<0:blockers.append({'field':'acl','errno':ctypes.get_errno(),'reason':'acl_set_fd_np failed'})
 finally:LIB.acl_free(ptr)
def _xattr_names_fd(fd):
 n=LIB.flistxattr(fd,None,0,0);err(n,'flistxattr length');buf=ctypes.create_string_buffer(n)
 if LIB.flistxattr(fd,buf,n,0)!=n:raise RuntimeError('xattr list changed')
 return [x for x in buf.raw.split(b'\0') if x]
def _apply_xattrs_fd(fd,xattrs,blockers):
 desired={b64(x['name_base64']) if x.get('name_base64') else x['name'].encode():b64(x['value_base64']) for x in xattrs}
 try: current=_xattr_names_fd(fd)
 except Exception as e:blockers.append({'field':'xattrs','reason':f'cannot list destination attrs: {type(e).__name__}: {e}'});current=[]
 for name in current:
  if name not in desired and LIB.fremovexattr(fd,name,0)<0:blockers.append({'field':'xattr_remove','name_base64':base64.b64encode(name).decode(),'errno':ctypes.get_errno()})
 for name,value in desired.items():
  buf=ctypes.create_string_buffer(value)
  if LIB.fsetxattr(fd,name,buf,len(value),0,0)<0:blockers.append({'field':'xattr_set','name_base64':base64.b64encode(name).decode(),'errno':ctypes.get_errno()})
def apply_fd_metadata(fd,captured_row):
 """Apply metadata to an already-open newly-created regular file or directory.
 Returns exact mismatches/blockers; never reads or writes file contents.
 """
 expected,birth,acl,xattrs=_meta(captured_row); before=os.fstat(fd); blockers=[];applied=[]
 target_uid=expected.get('uid');target_gid=expected.get('gid')
 if target_uid is not None and (before.st_uid!=target_uid or before.st_gid!=target_gid):
  try:os.fchown(fd,target_uid,target_gid);applied.append('owner')
  except OSError as e:blockers.append({'field':'owner','expected_uid':target_uid,'expected_gid':target_gid,'actual_uid':before.st_uid,'actual_gid':before.st_gid,'errno':e.errno,'reason':'ownership capability mismatch; source ownership preserved'})
 # Clear destination flags before changing other metadata; apply source flags last.
 cur=os.fstat(fd); target_flags=expected.get('flags',0)
 if getattr(cur,'st_flags',0) and getattr(cur,'st_flags',0)!=target_flags:
  if LIB.fchflags(fd,0)<0:blockers.append({'field':'flags_clear','errno':ctypes.get_errno()})
 mode=expected.get('mode')
 if mode is not None:
  try:os.fchmod(fd,mode & 0o7777);applied.append('mode')
  except OSError as e:blockers.append({'field':'mode','errno':e.errno})
 _set_acl_fd(fd,acl,blockers);applied.append('acl')
 _apply_xattrs_fd(fd,xattrs,blockers);applied.append('xattrs')
 if birth is not None:
  try:_set_birth_fd(fd,int(birth));applied.append('birthtime')
  except OSError as e:blockers.append({'field':'birthtime','errno':e.errno,'reason':str(e)})
 atime=expected.get('atime_ns');mtime=expected.get('mtime_ns')
 if atime is not None and mtime is not None:
  try:os.utime(fd,ns=(int(atime),int(mtime)));applied.append('atime_mtime')
  except OSError as e:blockers.append({'field':'atime_mtime','errno':e.errno})
 now=os.fstat(fd)
 if getattr(now,'st_flags',0)!=target_flags:
  if LIB.fchflags(fd,int(target_flags))<0:blockers.append({'field':'flags','expected':target_flags,'actual':getattr(now,'st_flags',0),'errno':ctypes.get_errno()})
  else:applied.append('flags')
 after=os.fstat(fd)
 mismatches=[]
 for key,actual in [('uid',after.st_uid),('gid',after.st_gid),('mode',stat.S_IMODE(after.st_mode)),('flags',getattr(after,'st_flags',0)),('atime_ns',getattr(after,'st_atime_ns',int(after.st_atime*1e9))),('mtime_ns',getattr(after,'st_mtime_ns',int(after.st_mtime*1e9)))]:
  wanted=expected.get(key)
  if wanted is not None and actual!=wanted:mismatches.append({'field':key,'expected':wanted,'actual':actual})
 if birth is not None:
  try:actual_birth=cap.birthtime_fd(fd)
  except OSError as e:actual_birth=None;blockers.append({'field':'birthtime_verify','errno':e.errno})
  if actual_birth is not None and actual_birth!=int(birth):mismatches.append({'field':'birthtime_ns','expected':int(birth),'actual':actual_birth})
 return {'applied':applied,'blockers':blockers,'mismatches':mismatches,'inode':after.st_ino,'device':after.st_dev,'nlink':after.st_nlink,'source_inode_restored':False}

def _open_parent_nofollow(path):
 path=Path(os.path.abspath(os.fspath(path)));parts=path.parts;fd=os.open(parts[0],cap.DIR_FLAGS)
 try:
  for p in parts[1:-1]:nxt=os.open(p,cap.DIR_FLAGS,dir_fd=fd);os.close(fd);fd=nxt
  return fd,parts[-1],path
 except Exception:os.close(fd);raise

def _apply_symlink_xattrs(path,xattrs,blockers):
 current=cap.xattrs_link(path); wanted={b64(x['name_base64']) if x.get('name_base64') else x['name'].encode():b64(x['value_base64']) for x in xattrs}; have={b64(x['name_base64']) for x in current}
 for name in have-wanted.keys():
  if LIB.removexattr(os.fsencode(path),name,cap.XATTR_NOFOLLOW)<0:blockers.append({'field':'xattr_remove','name_base64':base64.b64encode(name).decode(),'errno':ctypes.get_errno()})
 for name,value in wanted.items():
  buf=ctypes.create_string_buffer(value)
  if LIB.setxattr(os.fsencode(path),name,buf,len(value),0,cap.XATTR_NOFOLLOW)<0:blockers.append({'field':'xattr_set','name_base64':base64.b64encode(name).decode(),'errno':ctypes.get_errno()})
def _apply_link_acl(path,acl,blockers):
 if not acl or not acl.get('present'):
  if LIB.acl_delete_link_np(os.fsencode(path),ACL_TYPE_EXTENDED)<0 and ctypes.get_errno() not in (errno.ENOENT,errno.EINVAL,errno.ENOTSUP):blockers.append({'field':'acl_remove','errno':ctypes.get_errno()})
  return
 raw=b64(acl['text_base64']) if acl.get('text_base64') else acl.get('text','').encode();ptr=LIB.acl_from_text(raw+b'\0')
 if not ptr:blockers.append({'field':'acl','errno':ctypes.get_errno()});return
 try:
  if LIB.acl_set_link_np(os.fsencode(path),ptr,ACL_TYPE_EXTENDED)<0:blockers.append({'field':'acl','errno':ctypes.get_errno()})
 finally:LIB.acl_free(ptr)
def apply_symlink_metadata(path,captured_row):
 """Apply metadata to a newly-created symlink without following it (Darwin O_SYMLINK)."""
 expected,birth,acl,xattrs=_meta(captured_row);parent,name,path=_open_parent_nofollow(path);blockers=[];applied=[];fd=None
 try:
  st=os.stat(name,dir_fd=parent,follow_symlinks=False)
  if not stat.S_ISLNK(st.st_mode):return {'applied':[],'blockers':[{'field':'type','reason':'destination is not a symlink'}],'mismatches':[]}
  try:fd=os.open(name,os.O_RDONLY|O_SYMLINK,dir_fd=parent)
  except OSError as e:blockers.append({'field':'open_symlink_fd','errno':e.errno,'reason':str(e)})
  if birth is not None:
   attrs=cap.AttrList(5,0,0x200,0,0,0,0);data=ctypes.create_string_buffer(struct.pack('=qq',int(birth)//10**9,int(birth)%10**9),16)
   if LIB.setattrlistat(parent,os.fsencode(name),ctypes.byref(attrs),data,16,1)<0:blockers.append({'field':'birthtime','errno':ctypes.get_errno()})
   else:applied.append('birthtime')
  if fd is not None:
   actual=os.fstat(fd)
   if not stat.S_ISLNK(actual.st_mode):blockers.append({'field':'open_symlink_fd','reason':'O_SYMLINK descriptor did not refer to symlink'})
   uid,gid=expected.get('uid'),expected.get('gid')
   if uid is not None and (actual.st_uid!=uid or actual.st_gid!=gid):
    try:os.fchown(fd,uid,gid);applied.append('owner')
    except OSError as e:blockers.append({'field':'owner','expected_uid':uid,'expected_gid':gid,'actual_uid':actual.st_uid,'actual_gid':actual.st_gid,'errno':e.errno,'reason':'ownership capability mismatch; source ownership preserved'})
   flags=expected.get('flags',0)
   if getattr(actual,'st_flags',0)!=flags:
    if LIB.fchflags(fd,0)<0:blockers.append({'field':'flags_clear','errno':ctypes.get_errno()})
  try:_apply_link_acl(path,acl,blockers);applied.append('acl')
  except OSError as e:blockers.append({'field':'acl','errno':e.errno})
  try:_apply_symlink_xattrs(path,xattrs,blockers);applied.append('xattrs')
  except OSError as e:blockers.append({'field':'xattrs','errno':e.errno})
  # Try Darwin's no-follow chmod API; report an explicit mismatch if the
  # filesystem or platform refuses to preserve the captured symlink mode.
  mode=expected.get('mode'); current=os.stat(name,dir_fd=parent,follow_symlinks=False)
  if mode is not None and stat.S_IMODE(current.st_mode)!=mode:
   if LIB.lchmod(os.fsencode(path),int(mode)&0o7777)<0:blockers.append({'field':'mode','expected':mode,'actual':stat.S_IMODE(current.st_mode),'errno':ctypes.get_errno(),'reason':'lchmod could not restore symlink mode'})
   else:applied.append('mode')
  atime,mtime=expected.get('atime_ns'),expected.get('mtime_ns')
  if atime is not None and mtime is not None:
   ts=(Timespec*2)(Timespec(int(atime)//10**9,int(atime)%10**9),Timespec(int(mtime)//10**9,int(mtime)%10**9))
   if LIB.utimensat(parent,os.fsencode(name),ts,AT_SYMLINK_NOFOLLOW)<0:blockers.append({'field':'atime_mtime','errno':ctypes.get_errno()})
   else:applied.append('atime_mtime')
  if fd is not None:
   cur=os.fstat(fd)
   if getattr(cur,'st_flags',0)!=flags:
    if LIB.fchflags(fd,int(flags))<0:blockers.append({'field':'flags','expected':flags,'errno':ctypes.get_errno()})
    else:applied.append('flags')
  actual=cap.capture_path_nofollow(path)
  wanted_birth=int(birth) if birth is not None else None
  mismatches=[]
  actual_l=actual['lstat_after']
  for k in ('uid','gid','mode','flags','atime_ns','mtime_ns'):
   wanted=expected.get(k);got=actual_l.get(k)
   if wanted is not None and wanted!=got:mismatches.append({'field':k,'expected':wanted,'actual':got})
  actual_birth=actual.get('birthtime_ns_exact')
  if wanted_birth is not None and actual_birth!=wanted_birth:mismatches.append({'field':'birthtime_ns','expected':wanted_birth,'actual':actual_birth})
  if actual.get('acl')!=acl:mismatches.append({'field':'acl'})
  if actual.get('xattrs')!=xattrs:mismatches.append({'field':'xattrs'})
  return {'applied':applied,'blockers':blockers,'mismatches':mismatches,'inode':actual_l.get('inode'),'device':actual_l.get('device'),'nlink':actual_l.get('nlink'),'source_inode_restored':False}
 finally:
  if fd is not None:os.close(fd)
  os.close(parent)

def _find_fixture_sources():
 summary=json.loads((HERE/'summary.json').read_text()); file_row=None;dir_row=None;link_row=None;gid0_row=None
 for t in summary['trees']:
  with gzip.open(HERE/t['file'],'rt') as f:
   for line in f:
    d=json.loads(line)
    if d.get('type')=='regular_file' and d.get('xattrs') and d['current_lstat_after'].get('uid')==os.getuid() and d['current_lstat_after'].get('gid')==os.getgid() and file_row is None:file_row=d
    if d.get('type')=='directory' and d['path']!='.' and dir_row is None:dir_row=d
    if d.get('type')=='symlink' and link_row is None:link_row=d
    if d.get('type')=='regular_file' and d['current_lstat_after'].get('gid')==0 and gid0_row is None:gid0_row=d
    if file_row and dir_row and link_row and gid0_row:break
  if file_row and dir_row and link_row and gid0_row:break
 return file_row,dir_row,link_row,gid0_row

def _normalize_for_compare(d):
 l=d.get('current_lstat_after') or d.get('current_lstat_before') or d.get('lstat_after') or d.get('lstat') or d
 return {'uid':l.get('uid'),'gid':l.get('gid'),'mode':l.get('mode'),'flags':l.get('flags',0),'atime_ns':l.get('atime_ns'),'mtime_ns':l.get('mtime_ns'),
  'birthtime_ns':next((d.get(k) for k in ('birthtime_ns_exact_fd','birthtime_ns_exact_nofollow','birthtime_ns_exact','birthtime_ns') if d.get(k) is not None),None),'acl':d.get('acl'),'xattrs':d.get('xattrs') or []}
def _fixture_compare(expected,actual):
 a=_normalize_for_compare(actual);e=_normalize_for_compare(expected);return {k:{'expected':e[k],'actual':a[k],'match':e[k]==a[k]} for k in e}
def run_fixture_tests():
 FIX.mkdir(parents=True,exist_ok=True)
 src_file,src_dir,src_link,src_gid0=_find_fixture_sources()
 if not all((src_file,src_dir,src_link,src_gid0)):raise RuntimeError('fixture source metadata missing')
 (FIX/'regular-with-xattrs.bin').write_bytes(b'BalloonSpace metadata capability fixture\n')
 (FIX/'empty-directory').mkdir(exist_ok=True)
 target=src_link.get('symlink_target')
 if target is None:raise RuntimeError('source symlink target unavailable')
 link=FIX/'symlink';
 try:os.symlink(target,link)
 except FileExistsError:link.unlink();os.symlink(target,link)
 (FIX/'gid0-fallback.bin').write_bytes(b'GID 0 capability fallback fixture\n')
 results={}
 fd=os.open(FIX/'regular-with-xattrs.bin',os.O_RDWR|os.O_NOFOLLOW)
 try:
  results['regular_file_apply']=apply_fd_metadata(fd,src_file)
  actual=cap.capture_fd(fd);results['regular_file_comparison']=_fixture_compare(src_file,actual)
 finally:os.close(fd)
 dfd=os.open(FIX/'empty-directory',os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW)
 try:
  results['directory_apply']=apply_fd_metadata(dfd,src_dir)
  actual=cap.capture_fd(dfd);results['directory_comparison']=_fixture_compare(src_dir,actual)
 finally:os.close(dfd)
 results['symlink_apply']=apply_symlink_metadata(link,src_link);actual=cap.capture_path_nofollow(link);results['symlink_comparison']=_fixture_compare(src_link,actual)
 gfd=os.open(FIX/'gid0-fallback.bin',os.O_RDWR|os.O_NOFOLLOW)
 try:
  results['gid0_fallback_apply']=apply_fd_metadata(gfd,src_gid0)
  actual=cap.capture_fd(gfd);results['gid0_expected_owner']={'uid':src_gid0['current_lstat_after']['uid'],'gid':src_gid0['current_lstat_after']['gid']};results['gid0_actual_owner']={'uid':actual['uid'],'gid':actual['gid']}
 finally:os.close(gfd)
 results['fixture_scope']={'path':str(FIX),'only_new_fixture_paths_written':True,'source_files_modified':False,'source_contents_read':False}
 out=HERE/'apply-fixture-receipt.json';raw=(json.dumps(results,indent=2,sort_keys=True)+'\n').encode();out.write_bytes(raw);(HERE/'apply-fixture-receipt.sha256').write_text(hashlib.sha256(raw).hexdigest()+'  apply-fixture-receipt.json\n')
 return results,hashlib.sha256(raw).hexdigest()
if __name__=='__main__':
 r,h=run_fixture_tests();print(json.dumps({'receipt_sha256':h,'regular_blockers':len(r['regular_file_apply']['blockers']),'regular_mismatches':sum(not x['match'] for x in r['regular_file_comparison'].values()),'directory_blockers':len(r['directory_apply']['blockers']),'directory_mismatches':sum(not x['match'] for x in r['directory_comparison'].values()),'symlink_blockers':len(r['symlink_apply']['blockers']),'symlink_mismatches':sum(not x['match'] for x in r['symlink_comparison'].values()),'gid0_blockers':len(r['gid0_fallback_apply']['blockers']),'gid0_actual':r['gid0_actual_owner']}))
