#!/usr/bin/env python3
"""Capture no-follow filesystem metadata/xattrs for the 33 registered non-main worktrees.
No file contents are opened/read; xattrs are captured as metadata only. One worker.
"""
from __future__ import annotations
import base64, ctypes, errno, gzip, hashlib, json, os, shutil, stat, struct, sys
from collections import Counter, defaultdict
from datetime import datetime, timezone
from pathlib import Path

ROOT=Path('~/Documents/Dev/BalloonSpace')
BASE=ROOT/'data/investigations/storage-consolidation-20261014'
COVER=BASE/'report/coverage'
MAPS=BASE/'worktree-lifecycle/file-mapping'
HASHES=MAPS/'source-hashes'
OUT=MAPS/'source-metadata'
MIN_FREE=10*1024**3
MAX_OUTPUT=200*1024**2
BUF=1024*1024
DIR_FLAGS=os.O_RDONLY|getattr(os,'O_DIRECTORY',0)|getattr(os,'O_NOFOLLOW',0)|getattr(os,'O_CLOEXEC',0)
FILE_FLAGS=os.O_RDONLY|getattr(os,'O_NOFOLLOW',0)|getattr(os,'O_CLOEXEC',0)
LIB=ctypes.CDLL('/usr/lib/libSystem.B.dylib',use_errno=True)
LIB.acl_get_fd_np.argtypes=[ctypes.c_int,ctypes.c_int]; LIB.acl_get_fd_np.restype=ctypes.c_void_p
LIB.acl_to_text.argtypes=[ctypes.c_void_p,ctypes.POINTER(ctypes.c_ssize_t)]; LIB.acl_to_text.restype=ctypes.c_void_p
LIB.acl_free.argtypes=[ctypes.c_void_p]; LIB.acl_free.restype=ctypes.c_int
LIB.flistxattr.argtypes=[ctypes.c_int,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_int]; LIB.flistxattr.restype=ctypes.c_ssize_t
LIB.fgetxattr.argtypes=[ctypes.c_int,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int]; LIB.fgetxattr.restype=ctypes.c_ssize_t
LIB.listxattr.argtypes=[ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_int]; LIB.listxattr.restype=ctypes.c_ssize_t
LIB.getxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int]; LIB.getxattr.restype=ctypes.c_ssize_t
class AttrList(ctypes.Structure):
 _fields_=[('bitmapcount',ctypes.c_ushort),('reserved',ctypes.c_ushort),('commonattr',ctypes.c_uint32),('volattr',ctypes.c_uint32),('dirattr',ctypes.c_uint32),('fileattr',ctypes.c_uint32),('forkattr',ctypes.c_uint32)]
LIB.fgetattrlist.argtypes=[ctypes.c_int,ctypes.POINTER(AttrList),ctypes.c_void_p,ctypes.c_size_t,ctypes.c_ulong]; LIB.fgetattrlist.restype=ctypes.c_int
LIB.getattrlistat.argtypes=[ctypes.c_int,ctypes.c_char_p,ctypes.POINTER(AttrList),ctypes.c_void_p,ctypes.c_size_t,ctypes.c_ulong]; LIB.getattrlistat.restype=ctypes.c_int
LIB.acl_get_link_np.argtypes=[ctypes.c_char_p,ctypes.c_int]; LIB.acl_get_link_np.restype=ctypes.c_void_p
XATTR_NOFOLLOW=0x0001
PROTECTED_COMPONENTS={'.aws','.ssh','.codex','keychain','keychains','credentials','credential','secrets','secret','signing'}
import re
PROTECTED_RE=re.compile(r'(?i)(^|/)(\.env(?:\.[^/]*)?|id_rsa|id_ed25519|.*(?:private.?key|credential|secret|signing).*)($|/)|\.(?:p12|pfx|pem|key)$')
ADMIN_ALLOWED={'AUTO_MERGE','CLAUDE_BASE','COMMIT_EDITMSG','HEAD','ORIG_HEAD','commondir','gitdir','index','logs/HEAD','info/sparse-checkout','codex-thread.json','codex-synced-branch.json','config.worktree'}

def protected(path):
 parts=path.replace('\\','/').split('/')
 if any(x.lower() in PROTECTED_COMPONENTS for x in parts): return True
 return bool(PROTECTED_RE.search(path))
def b64(b): return base64.b64encode(b).decode('ascii')
def sha(b): return hashlib.sha256(b).hexdigest()
def ck(rc,name):
 if rc<0: raise OSError(ctypes.get_errno(),name)
def stamp(s):
 return {'device':s.st_dev,'inode':s.st_ino,'type':'directory' if stat.S_ISDIR(s.st_mode) else 'regular_file' if stat.S_ISREG(s.st_mode) else 'symlink' if stat.S_ISLNK(s.st_mode) else 'other',
 'mode':stat.S_IMODE(s.st_mode),'mode_with_type':s.st_mode,'uid':s.st_uid,'gid':s.st_gid,'size_bytes':s.st_size,
 'nlink':s.st_nlink,'flags':getattr(s,'st_flags',0),'atime_ns':getattr(s,'st_atime_ns',int(s.st_atime*1e9)),
 'mtime_ns':getattr(s,'st_mtime_ns',int(s.st_mtime*1e9)),'ctime_ns':getattr(s,'st_ctime_ns',int(s.st_ctime*1e9)),
 'birthtime_ns':(getattr(s,'st_birthtime_ns',None) or int(getattr(s,'st_birthtime',0)*1e9)),'blocks512':getattr(s,'st_blocks',0)}
def sig(s):
 return (s.st_dev,s.st_ino,s.st_mode,s.st_uid,s.st_gid,s.st_size,s.st_nlink,getattr(s,'st_flags',0),
 getattr(s,'st_atime_ns',int(s.st_atime*1e9)),getattr(s,'st_mtime_ns',int(s.st_mtime*1e9)),getattr(s,'st_ctime_ns',int(s.st_ctime*1e9)))
def birthtime_fd(fd):
 attrs=AttrList(5,0,0x200,0,0,0,0); buf=ctypes.create_string_buffer(20)
 ck(LIB.fgetattrlist(fd,ctypes.byref(attrs),buf,20,0),'fgetattrlist birthtime')
 if struct.unpack_from('=I',buf.raw)[0]!=20: raise RuntimeError('unexpected birthtime attribute length')
 sec,nsec=struct.unpack_from('=qq',buf.raw,4); return sec*10**9+nsec
def birthtime_link_nofollow(parentfd,name):
 attrs=AttrList(5,0,0x200,0,0,0,0); buf=ctypes.create_string_buffer(20)
 ck(LIB.getattrlistat(parentfd,os.fsencode(name),ctypes.byref(attrs),buf,20,1),'getattrlistat nofollow birthtime')
 if struct.unpack_from('=I',buf.raw)[0]!=20: raise RuntimeError('unexpected symlink birthtime attribute length')
 sec,nsec=struct.unpack_from('=qq',buf.raw,4); return sec*10**9+nsec
def acl_link_nofollow(abs_path):
 p=LIB.acl_get_link_np(os.fsencode(abs_path),0x100)
 if not p:
  e=ctypes.get_errno()
  if e==errno.ENOENT: return {'present':False,'text':None,'text_base64':None,'sha256':None}
  raise OSError(e,'acl_get_link_np')
 n=ctypes.c_ssize_t(); t=LIB.acl_to_text(p,ctypes.byref(n))
 if not t:
  LIB.acl_free(p); raise OSError(ctypes.get_errno(),'acl_to_text symlink')
 try:
  raw=ctypes.string_at(t,n.value); return {'present':True,'text':raw.decode('utf-8','surrogateescape'),'text_base64':b64(raw),'sha256':sha(raw)}
 finally: LIB.acl_free(t); LIB.acl_free(p)
def acl_fd(fd):
 p=LIB.acl_get_fd_np(fd,0x100)
 if not p:
  e=ctypes.get_errno()
  if e==errno.ENOENT: return {'present':False,'text':None,'text_base64':None,'sha256':None}
  raise OSError(e,'acl_get_fd_np')
 n=ctypes.c_ssize_t(); t=LIB.acl_to_text(p,ctypes.byref(n))
 if not t:
  LIB.acl_free(p); raise OSError(ctypes.get_errno(),'acl_to_text')
 try:
  raw=ctypes.string_at(t,n.value); return {'present':True,'text':raw.decode('utf-8','surrogateescape'),'text_base64':b64(raw),'sha256':sha(raw)}
 finally: LIB.acl_free(t); LIB.acl_free(p)
def xattrs_fd(fd):
 n=LIB.flistxattr(fd,None,0,0); ck(n,'flistxattr length')
 names=ctypes.create_string_buffer(n)
 if LIB.flistxattr(fd,names,n,0)!=n: raise RuntimeError('xattr names changed during capture')
 return xattr_values([x for x in names.raw.split(b'\0') if x],lambda name,size,buf:LIB.fgetxattr(fd,name,buf,size,0,0),'fgetxattr')
def xattrs_link(abs_path):
 path=os.fsencode(abs_path); n=LIB.listxattr(path,None,0,XATTR_NOFOLLOW); ck(n,'listxattr nofollow length')
 names=ctypes.create_string_buffer(n)
 if LIB.listxattr(path,names,n,XATTR_NOFOLLOW)!=n: raise RuntimeError('symlink xattr names changed')
 return xattr_values([x for x in names.raw.split(b'\0') if x],lambda name,size,buf:LIB.getxattr(path,name,buf,size,0,XATTR_NOFOLLOW),'getxattr nofollow')
def capture_fd(fd):
 """Return exact no-content metadata for an already-open regular file or directory."""
 before=os.fstat(fd)
 if not (stat.S_ISREG(before.st_mode) or stat.S_ISDIR(before.st_mode)):
  raise ValueError('capture_fd accepts only regular files and directories')
 out=stamp(before); out['birthtime_ns_exact']=birthtime_fd(fd); out['acl']=acl_fd(fd); out['xattrs']=xattrs_fd(fd)
 after=os.fstat(fd); out['stable_during_capture']=sig(before)==sig(after); out['after']=stamp(after)
 if not out['stable_during_capture']: raise RuntimeError('metadata changed during capture_fd')
 return out

def capture_path_nofollow(path):
 """Capture a path without following any path component or the final symlink."""
 path=Path(os.path.abspath(os.fspath(path))); parts=path.parts
 fd=os.open(parts[0],DIR_FLAGS)
 try:
  for component in parts[1:-1]:
   nxt=os.open(component,DIR_FLAGS,dir_fd=fd); os.close(fd); fd=nxt
  name=parts[-1]
  before=os.stat(name,dir_fd=fd,follow_symlinks=False); out={'lstat_before':stamp(before),'path':str(path)}
  if stat.S_ISLNK(before.st_mode):
   out['symlink_target']=os.readlink(name,dir_fd=fd); out['birthtime_ns_exact']=birthtime_link_nofollow(fd,name)
   out['acl']=acl_link_nofollow(path); out['xattrs']=xattrs_link(path)
   after=os.stat(name,dir_fd=fd,follow_symlinks=False)
  elif stat.S_ISREG(before.st_mode) or stat.S_ISDIR(before.st_mode):
   child=os.open(name,FILE_FLAGS|(getattr(os,'O_DIRECTORY',0) if stat.S_ISDIR(before.st_mode) else 0),dir_fd=fd)
   try:
    captured=capture_fd(child); after=os.fstat(child); out.update({k:v for k,v in captured.items() if k not in ('after','stable_during_capture')})
   finally: os.close(child)
  else:
   out['birthtime_ns_exact']=out['lstat_before']['birthtime_ns']; out['acl']=None; out['xattrs']=None; after=os.stat(name,dir_fd=fd,follow_symlinks=False)
  out['lstat_after']=stamp(after); out['stable_during_capture']=sig(before)==sig(after)
  if not out['stable_during_capture']: raise RuntimeError('metadata changed during capture_path_nofollow')
  return out
 finally: os.close(fd)

def xattr_values(names,getter,op):
 out=[]
 for name in sorted(names):
  length=getter(name,0,None)
  ck(length,op+' length')
  data=ctypes.create_string_buffer(length)
  got=getter(name,length,data)
  if got!=length: raise RuntimeError('xattr value changed during capture')
  raw=data.raw[:length]
  out.append({'name':os.fsdecode(name),'name_base64':b64(name),'size_bytes':length,'value_base64':b64(raw),'sha256':sha(raw)})
 return out
def nofollow_open(rootfd,rel):
 if rel=='.': return os.dup(rootfd),None
 parts=rel.split('/')
 if any(p in ('','.','..') for p in parts): raise ValueError('unsafe path')
 fd=os.dup(rootfd)
 try:
  for p in parts[:-1]:
   nxt=os.open(p,DIR_FLAGS,dir_fd=fd); os.close(fd); fd=nxt
  return fd,parts[-1]
 except Exception: os.close(fd); raise
def same_pin(cur,pin):
 if not pin or not pin.get('exists',True): return True
 checks={'size_bytes':pin.get('size_bytes'),'mode':pin.get('mode'),'uid':pin.get('uid'),'gid':pin.get('gid'),'mtime_ns':pin.get('mtime_ns'),'ctime_ns':pin.get('ctime_ns'),'device':pin.get('device'),'inode':pin.get('inode'),'nlink':pin.get('nlink'),'flags':pin.get('flags')}
 for key,value in checks.items():
  if value is not None and cur.get(key)!=value: return False
 return True
def load_pins(identity):
 p=HASHES/f'{identity}-source-hashes.jsonl.gz'; d={}
 with gzip.open(p,'rt',encoding='utf-8') as f:
  for line in f:
   r=json.loads(line); d[r['path']]=r
 return d
def owner_type(d): return (str(d.get('uid')),str(d.get('gid')),d.get('type'))

