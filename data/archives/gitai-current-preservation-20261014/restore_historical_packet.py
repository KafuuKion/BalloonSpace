#!/usr/bin/env python3
"""Restore one frozen GitAI packet into a NEW project-data directory.

The frozen packet program is SHA-verified before import. Its source capture entry
point is never called. Only its PROJECT literal is rebound in memory for recovery
at an explicit project location; archived bytes and metadata stay unchanged.
"""
import argparse,hashlib,json,os,stat,sys,types
from pathlib import Path
sys.dont_write_bytecode=True
def read_regular(p,maximum):
 flags=os.O_RDONLY|os.O_NOFOLLOW|os.O_CLOEXEC
 def parent_fd():
  d=os.open('/',flags|os.O_DIRECTORY)
  try:
   for part in p.parent.parts[1:]:
    n=os.open(part,flags|os.O_DIRECTORY,dir_fd=d);os.close(d);d=n
   return d
  except BaseException:os.close(d);raise
 def identity(s):return (s.st_dev,s.st_ino,s.st_mode,s.st_uid,s.st_gid,s.st_size,s.st_nlink,getattr(s,'st_flags',0),s.st_mtime_ns,s.st_ctime_ns)
 parent=parent_fd();fd=None
 try:
  before=os.stat(p.name,dir_fd=parent,follow_symlinks=False)
  fd=os.open(p.name,flags,dir_fd=parent)
  s=os.fstat(fd)
  if identity(s)!=identity(before):raise RuntimeError('Control pathname/FD identity differs')
  if not stat.S_ISREG(s.st_mode) or s.st_nlink!=1 or s.st_size>maximum:raise RuntimeError('Unexpected control identity/size')
  data=b''
  while True:
   b=os.read(fd,1048576)
   if not b:break
   data+=b
   if len(data)>maximum:raise RuntimeError('Control grew beyond bound')
  t=os.fstat(fd)
  current_parent=parent_fd()
  try:
   after=os.stat(p.name,dir_fd=current_parent,follow_symlinks=False)
   if identity(s)!=identity(t) or identity(s)!=identity(after) or (os.fstat(parent).st_dev,os.fstat(parent).st_ino)!=(os.fstat(current_parent).st_dev,os.fstat(current_parent).st_ino):raise RuntimeError('Control or an ancestor changed')
  finally:os.close(current_parent)
  return data
 finally:
  if fd is not None:os.close(fd)
  os.close(parent)
def main():
 p=argparse.ArgumentParser(description=__doc__)
 p.add_argument('--project-root',required=True)
 p.add_argument('--packet',required=True)
 p.add_argument('--manifest-sha256',required=True)
 p.add_argument('--destination',required=True)
 a=p.parse_args()
 root=Path(a.project_root);packet=Path(a.packet);dest=Path(a.destination)
 if not all(q.is_absolute() and '..' not in q.parts for q in (root,packet,dest)):raise RuntimeError('Explicit absolute literal paths required')
 if not packet.is_relative_to(root/'data') or not dest.is_relative_to(root/'data') or packet==dest or dest.is_relative_to(packet) or packet.is_relative_to(dest):raise RuntimeError('Separate project-data packet/destination required')
 mb=read_regular(packet/'manifest.json',128*1024**2)
 if hashlib.sha256(mb).hexdigest()!=a.manifest_sha256:raise RuntimeError('Manifest pin differs')
 m=json.loads(mb);program=read_regular(packet/'program.py',2*1024**2)
 if hashlib.sha256(program).hexdigest()!=m['program_sha256']:raise RuntimeError('Frozen restore program pin differs')
 h=types.ModuleType('frozen_gitai_recovery');h.__file__=str(packet/'program.py')
 exec(compile(program,h.__file__,'exec'),h.__dict__)
 frozen_read=h.read_exact_file
 def pinned_read(path,limit):
  b=frozen_read(path,limit)
  if Path(path)==packet/'manifest.json' and b!=mb:raise RuntimeError('Externally pinned manifest changed before restore')
  if Path(path)==packet/'program.py' and b!=program:raise RuntimeError('Externally pinned program changed before restore')
  return b
 h.read_exact_file=pinned_read
 h.PROJECT=root
 h.ARCHIVES=root/'data/archives/gitai-current-preservation-20261014'
 h.FLOOR=10*1024**3
 # The frozen archive-only function verifies all carrier/member/recipe hashes,
 # body SHA/size/pathsets, owner/Mac metadata, private inodes and immediate times.
 result=h.restore_packet(str(packet),str(dest))
 print(json.dumps({'actual_restore_pass':True,'explicit_project_root':str(root),'standing_floor_bytes':h.FLOOR,'source_git_or_registry_read':False,**result}))
if __name__=='__main__':main()
