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

def main():
 OUT.mkdir(parents=True,exist_ok=True)
 free0=shutil.disk_usage(OUT).free
 if free0<MIN_FREE: raise RuntimeError(f'free-space gate: {free0}')
 maps=json.loads((MAPS/'summary.json').read_text())
 registry=json.loads((COVER/'git-worktree-registry.json').read_text())
 ov=json.loads((COVER/'worktree-overview.json').read_text())
 reg_by_path={x['path']:x for x in registry['worktrees']}
 ov_by_root={x['root_id']:x for x in ov['worktrees']}
 tree_by_path={x['path']:x for x in maps['worktrees']}
 map_by_identity={x['identity']:x for x in maps['worktrees']}
 root_to_identity={reg_by_path[x['path']]['root_id']:x['identity'] for x in maps['worktrees']}
 clearance={}
 with gzip.open(MAPS/'cleared-rows.jsonl.gz','rt',encoding='utf-8') as f:
  for line in f:
   d=json.loads(line); clearance[(d['identity'],d['relative_path'])]=d['clearance']
 protected_exact=set(clearance)
 admin_screen=json.loads((BASE/'worktree-lifecycle/admin-metadata-screen.json').read_text())
 summary={'schema':'balloonspace-worktree-source-metadata/v1','created_utc':datetime.now(timezone.utc).isoformat(),
  'worktree_count':33,'workers':1,'buffer_bytes':BUF,'minimum_free_bytes':MIN_FREE,'initial_free_bytes':free0,'max_output_bytes':MAX_OUTPUT,
  'scope':'33 exact registered non-main project-owned worktrees plus their exact Git admin sentinels/admin directories and only screened controller files.',
  'content_policy':'No source file contents were read. Files/directories opened only for fstat, ACL, xattr and birthtime metadata. Symlinks were not followed; xattrs queried with XATTR_NOFOLLOW. Protected paths without exact-nine clearance received lstat metadata only and blockers.',
  'trees':[],'administrative':[],'ownership':{'current_uid':os.getuid(),'current_gid':os.getgid(),'current_supplementary_groups':os.getgroups(),'per_tree':{},'owner_pairs':{},'gid0_total':{}},'blockers':[]}
 ownerpairs=defaultdict(Counter); gid0=defaultdict(Counter)
 entries=COVER/'entries.jsonl.gz'
 current_root=None; rootfd=None; outgz=None; outpath=None; pinrows={}; treeinfo=None; treecounts=Counter(); typebytes=Counter(); output_start=0; tree_blockers=[]
 def close_tree():
  nonlocal rootfd,outgz,treeinfo,treecounts,typebytes,tree_blockers,outpath,output_start
  if outgz is None:return
  outgz.close(); digest=hashlib.sha256(outpath.read_bytes()).hexdigest(); size=outpath.stat().st_size
  rec={'root_id':current_root,'identity':treeinfo['identity'],'worktree_path':treeinfo['path'],'file':outpath.name,'sha256':digest,'compressed_bytes':size,
    'path_count':sum(treecounts.values()),'type_counts':dict(treecounts),'type_logical_bytes':dict(typebytes),'blocker_count':len(tree_blockers),'blockers_sample':tree_blockers[:50]}
  summary['trees'].append(rec); summary['blockers'].extend({'identity':treeinfo['identity'],**b} for b in tree_blockers)
  outgz=None; rootfd=None
 emitted_rows=0
 def emit(gz,row):
  nonlocal emitted_rows
  gz.write(json.dumps(row,ensure_ascii=True,separators=(',',':'))+'\n'); emitted_rows+=1
  if emitted_rows%1000==0 and sum(p.stat().st_size for p in OUT.glob('*.jsonl.gz'))>MAX_OUTPUT: raise RuntimeError('200 MiB metadata output budget reached')
 with gzip.open(entries,'rt',encoding='utf-8') as covf:
  for line in covf:
   c=json.loads(line); rid=c['root_id']
   if rid=='main-project': continue
   if current_root!=rid:
    close_tree(); current_root=rid
    ident=root_to_identity.get(rid)
    if not ident: raise RuntimeError('coverage root absent from registered worktrees: '+rid)
    treeinfo=map_by_identity[ident]; root=Path(treeinfo['path']); rootfd=os.open(root,DIR_FLAGS)
    pinrows=load_pins(ident); treecounts=Counter(); typebytes=Counter(); tree_blockers=[]
    outpath=OUT/f'{ident}-metadata.jsonl.gz'; outgz=gzip.open(outpath,'wt',encoding='utf-8',compresslevel=6)
   rel=c['path']; kind=c['type']; key=(treeinfo['identity'],rel); is_prot=protected(rel); clr=clearance.get(key)
   before=None; after=None; descriptor=None; parentfd=None; name=None; reasons=[]; acl=None; attrs=None; linktarget=None; btime=None
   try:
    parentfd,name=nofollow_open(rootfd,rel)
    before=os.fstat(rootfd) if name is None else os.stat(name,dir_fd=parentfd,follow_symlinks=False)
    current=stamp(before)
    # Check immutable coverage pins, then stronger source-hash after-lstat pin where available.
    if not same_pin(current,c): reasons.append('current lstat differs from frozen coverage pin')
    pin=pinrows.get(rel)
    if pin and not same_pin(current,pin.get('source_after_lstat') or {}): reasons.append('current lstat differs from source-hash after-lstat pin')
    allowed_xmeta=(not is_prot) or key in protected_exact
    if stat.S_ISLNK(before.st_mode):
     linktarget=os.readlink(name,dir_fd=parentfd)
     try:
      attrs=xattrs_link(root/rel) if allowed_xmeta else None
     except OSError as e: reasons.append(f'xattr nofollow read failed: {e.errno}')
     after=os.stat(name,dir_fd=parentfd,follow_symlinks=False)
     btime_ns=birthtime_link_nofollow(parentfd,name)
     if allowed_xmeta: acl=acl_link_nofollow(root/rel)
     else: reasons.append('protected path lacks exact clearance; ACL/xattrs withheld')
    elif stat.S_ISREG(before.st_mode) or stat.S_ISDIR(before.st_mode):
     flags=FILE_FLAGS|(getattr(os,'O_DIRECTORY',0) if stat.S_ISDIR(before.st_mode) else 0)
     descriptor=os.open(name,flags,dir_fd=parentfd) if name is not None else os.dup(rootfd)
     fd_before=os.fstat(descriptor)
     if sig(fd_before)!=sig(before): reasons.append('opened descriptor differs from no-follow lstat')
     btime_ns=birthtime_fd(descriptor)
     if allowed_xmeta:
      acl=acl_fd(descriptor); attrs=xattrs_fd(descriptor)
     else: reasons.append('protected path lacks exact clearance; ACL/xattrs withheld')
     after=os.fstat(descriptor)
     if sig(fd_before)!=sig(after): reasons.append('metadata changed during metadata capture')
    else:
     after=os.stat(name,dir_fd=parentfd,follow_symlinks=False) if name is not None else os.fstat(rootfd)
     btime_ns=current['birthtime_ns']; reasons.append('unsupported filesystem object type; only lstat metadata captured')
    current_after=stamp(after)
    # Ensure the symlink itself stayed stable, including link target.
    if sig(before)!=sig(after): reasons.append('lstat metadata changed during capture')
    row={'root_id':rid,'identity':treeinfo['identity'],'path':rel,'type':kind,'current_lstat_before':current,'current_lstat_after':current_after,
      'matches_coverage_pin':same_pin(current,c),'matches_source_hash_pin':None if not pin else same_pin(current,pin.get('source_after_lstat') or {}),
      'birthtime_ns_exact_fd':btime_ns if (stat.S_ISREG(before.st_mode) or stat.S_ISDIR(before.st_mode)) else None,
      'birthtime_ns_exact_nofollow':btime_ns if stat.S_ISLNK(before.st_mode) else None,'symlink_target':linktarget,
      'acl':acl,'xattrs':attrs,'acl_xattr_policy':'captured' if allowed_xmeta else 'withheld-protected-path',
      'metadata_only_blocker':bool(is_prot and not allowed_xmeta),'errors':reasons}
    emit(outgz,row); treecounts[kind]+=1; typebytes[kind]+=c.get('size_bytes',0) or 0
    ownerpairs[(current['uid'],current['gid'])]['entries']+=1; ownerpairs[(current['uid'],current['gid'])]['logical_bytes']+=c.get('size_bytes',0) or 0; ownerpairs[(current['uid'],current['gid'])][kind+'_entries']+=1
    if current['gid']==0:
     q=gid0[ident]; q[kind+'_entries']+=1; q[kind+'_logical_bytes']+=c.get('size_bytes',0) or 0
    for er in reasons:
     tree_blockers.append({'path':rel,'reason':er})
   except Exception as e:
    tree_blockers.append({'path':rel,'reason':f'metadata capture error: {type(e).__name__}: {str(e)[:240]}'})
    emit(outgz,{'root_id':rid,'identity':treeinfo['identity'],'path':rel,'type':kind,'metadata_capture_error':f'{type(e).__name__}: {str(e)[:240]}','metadata_only_blocker':is_prot and not clr})
   finally:
    if descriptor is not None: os.close(descriptor)
    if parentfd is not None: os.close(parentfd)
  close_tree()
 # Capture per-admin directories, exact screened files, and each worktree .git sentinel; never follow config pointers.
 admin_out=OUT/'admin-metadata.jsonl.gz'; admin_blockers=[]; admin_count=0
 with gzip.open(admin_out,'wt',encoding='utf-8',compresslevel=6) as z:
  for w in admin_screen['worktrees']:
   wt=Path(w['worktree']); ident=tree_by_path.get(str(wt),{}).get('identity'); admin=Path(w['admin_dir'])
   for label,path,kind in [('worktree_git_sentinel',wt/'.git','sentinel'),('admin_directory',admin,'directory')]:
    try:
     st=os.lstat(path); row={'identity':ident,'worktree':str(wt),'kind':kind,'path':str(path),'lstat':stamp(st),'acl':None,'xattrs':None,'symlink_target':None,'errors':[]}
     if stat.S_ISLNK(st.st_mode): row['symlink_target']=os.readlink(path); row['xattrs']=xattrs_link(path)
     elif stat.S_ISREG(st.st_mode) or stat.S_ISDIR(st.st_mode):
      fd=os.open(path,FILE_FLAGS|(getattr(os,'O_DIRECTORY',0) if stat.S_ISDIR(st.st_mode) else 0)); fs=os.fstat(fd)
      row['birthtime_ns_exact_fd']=birthtime_fd(fd); row['acl']=acl_fd(fd); row['xattrs']=xattrs_fd(fd); row['lstat_after']=stamp(os.fstat(fd));
      if sig(st)!=sig(fs) or sig(fs)!=sig(os.fstat(fd)): row['errors'].append('metadata changed during capture')
      os.close(fd)
     emit(z,row); admin_count+=1
    except Exception as e:
     emit(z,{'identity':ident,'worktree':str(wt),'kind':kind,'path':str(path),'error':f'{type(e).__name__}: {str(e)[:240]}' }); admin_blockers.append({'path':str(path),'error':type(e).__name__})
   for f in w['files']:
    rel=f.get('relative_admin_path','')
    if rel not in ADMIN_ALLOWED: continue
    path=Path(f['path'])
    try:
     st=os.lstat(path); parent=path.parent; pfd=os.open(parent,DIR_FLAGS); fd=None
     if stat.S_ISLNK(st.st_mode):
      row={'identity':ident,'worktree':str(wt),'kind':'admin_control','relative_admin_path':rel,'path':str(path),'lstat':stamp(st),'symlink_target':os.readlink(path),'xattrs':xattrs_link(path),'acl':None,'errors':[]}
     else:
      fd=os.open(path,FILE_FLAGS,dir_fd=pfd); fs=os.fstat(fd); row={'identity':ident,'worktree':str(wt),'kind':'admin_control','relative_admin_path':rel,'path':str(path),'lstat':stamp(fs),'birthtime_ns_exact_fd':birthtime_fd(fd),'acl':acl_fd(fd),'xattrs':xattrs_fd(fd),'errors':[]}
      if sig(st)!=sig(fs) or sig(fs)!=sig(os.fstat(fd)): row['errors'].append('metadata changed during capture')
      os.close(fd)
     os.close(pfd); stamped=stamp(st); row['matches_admin_screen_pin']=all((stamped.get('mode_with_type') if k=='mode' else stamped.get(k))==f.get(k) for k in ('mode','uid','gid','mtime_ns','flags','inode','device'))
     emit(z,row); admin_count+=1
    except Exception as e:
     emit(z,{'identity':ident,'worktree':str(wt),'kind':'admin_control','relative_admin_path':rel,'path':str(path),'error':f'{type(e).__name__}: {str(e)[:240]}' }); admin_blockers.append({'path':str(path),'error':type(e).__name__})
 with admin_out.open('rb') as f: admin_sha=hashlib.file_digest(f,'sha256').hexdigest()
 summary['administrative']={'file':'admin-metadata.jsonl.gz','sha256':admin_sha,'record_count':admin_count,'blockers':admin_blockers,'allowed_control_basenames':sorted(ADMIN_ALLOWED),'pointer_targets_followed':False}
 summary['ownership']['owner_pairs']={f'{u}:{g}':{**dict(v),'within_current_capability':u in (os.getuid(),0) and g in set(os.getgroups())|{os.getgid(),0}} for (u,g),v in sorted(ownerpairs.items())}
 summary['ownership']['per_tree']={k:dict(v) for k,v in sorted(gid0.items())}
 summary['ownership']['gid0_total']={}
 for v in gid0.values():
  for k,n in v.items(): summary['ownership']['gid0_total'][k]=summary['ownership']['gid0_total'].get(k,0)+n
 summary['blocker_count']=len(summary['blockers'])+len(admin_blockers)
 summary['compressed_output_bytes']=sum(p.stat().st_size for p in OUT.glob('*.jsonl.gz'))
 summary['final_free_bytes']=shutil.disk_usage(OUT).free
 if summary['compressed_output_bytes']>MAX_OUTPUT: raise RuntimeError('metadata output exceeds 200 MiB')
 if summary['final_free_bytes']<MIN_FREE: raise RuntimeError('free-space floor violated after metadata capture')
 b=(json.dumps(summary,indent=2,sort_keys=True)+'\n').encode(); (OUT/'summary.json').write_bytes(b)
 (OUT/'summary.sha256').write_text(sha(b)+'  summary.json\n')
 print(json.dumps({'worktrees':len(summary['trees']),'source_records':sum(x['path_count'] for x in summary['trees']),'blockers':summary['blocker_count'],'compressed_output_bytes':summary['compressed_output_bytes'],'gid0':summary['ownership']['gid0_total'],'sha256':sha(b),'free_bytes':summary['final_free_bytes']}))
if __name__=='__main__':main()
