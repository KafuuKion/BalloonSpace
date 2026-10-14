#!/usr/bin/env python3
"""Restore complete historical signed app trees, archive-only, offscreen, no overwrite."""
import argparse,ctypes,datetime,hashlib,json,os,stat,subprocess,sys,tarfile
from pathlib import Path
sys.dont_write_bytecode=True
import capture_source_metadata as cap
import apply_source_metadata as apply

def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def digest(p):
 h=hashlib.sha256()
 with open(p,'rb') as f:
  for b in iter(lambda:f.read(1024*1024),b''):h.update(b)
 return h.hexdigest()
def stable(r):
 n=apply._normalize_for_compare(r);n.pop('atime_ns',None);return n

def safe(s):
 return bool(s) and not s.startswith('/') and all(v not in ('','.','..') for v in s.split('/'))
def floor(p,extra=0):
 v=os.statvfs(p)
 if v.f_bavail*v.f_frsize<10*1024**3+extra:raise RuntimeError('10 GiB floor plus restoration reservation required')
def nofollow_parents(path):
 path=path.absolute()
 for ancestor in reversed(path.parents):
  st=ancestor.lstat()
  if not stat.S_ISDIR(st.st_mode):raise RuntimeError('Destination parent must be a real directory, no symlink')

def entries(root):
 result=[]
 def walk(p):
  result.append(str(p.relative_to(root)))
  if p.is_dir() and not p.is_symlink():
   for q in sorted(p.iterdir()):walk(q)
 for p in sorted((root/'build').iterdir()):walk(p)
 return sorted(result)
def apply_row(p,row):
 if row['type']=='symlink':
  result=apply.apply_symlink_metadata(p,row['metadata'])
 else:
  fd=os.open(p,os.O_RDONLY|os.O_NOFOLLOW|(os.O_DIRECTORY if row['type']=='directory' else 0))
  try:
   result=apply.apply_fd_metadata(fd,row['metadata'])
   # fchflags may synchronize FinderInfo; reapply opaque source xattrs last.
   blockers=[];apply._apply_xattrs_fd(fd,apply._meta(row['metadata'])[3],blockers)
   result['blockers'].extend(blockers)
  finally:os.close(fd)
 if result['blockers'] or result['mismatches']:raise RuntimeError('Exact metadata API mismatch: '+row['path']+' '+json.dumps(result))
 actual=cap.capture_path_nofollow(p)
 if apply._normalize_for_compare(row['metadata'])!=apply._normalize_for_compare(actual):raise RuntimeError('Exact full metadata differs: '+row['path'])
 return actual

def restore(archive,destination,expected_sha,member_manifest):
 archive=archive.absolute();destination=destination.absolute()
 if destination.exists() or destination.is_symlink():raise RuntimeError('Destination must not exist; use a new empty namespace')
 if archive.is_symlink() or digest(archive)!=expected_sha:raise RuntimeError('Archive content identity differs')
 expected=json.loads(member_manifest.read_text())
 with tarfile.open(archive,'r:xz') as t:
  raw=t.extractfile('control/source-manifest.json').read();manifest=json.loads(raw)
 if hashlib.sha256(raw).hexdigest()!=expected['members']['control/source-manifest.json']['sha256']:raise RuntimeError('Source manifest member differs')
 rows=manifest['entries'];paths=[r['path'] for r in rows]
 if len(paths)!=len(set(paths)) or any(not safe(p) for p in paths):raise RuntimeError('Invalid source pathset')
 nofollow_parents(destination);floor(destination.parent,sum(r.get('bytes',0) for r in rows));destination.mkdir()
 seen={};nfiles=0
 with tarfile.open(archive,'r|xz') as t:
  for m in t:
   if m.name not in expected['members'] or not safe(m.name) or m.name in seen:raise RuntimeError('Unexpected archive member '+m.name)
   pin=expected['members'][m.name];kind='directory' if m.isdir() else 'symlink' if m.issym() else 'regular_file' if m.isfile() else 'other'
   if kind!=pin['type']:raise RuntimeError('Archive member type differs')
   if m.name.startswith('control/'):
    if not m.isfile():raise RuntimeError('Invalid control member')
    data=t.extractfile(m).read()
    if len(data)!=pin['bytes'] or hashlib.sha256(data).hexdigest()!=pin['sha256']:raise RuntimeError('Control hash differs')
   elif m.name.startswith('payload/'):
    rel=m.name[len('payload/'):];p=destination/rel;p.parent.mkdir(parents=True,exist_ok=True);nofollow_parents(p)
    if p.exists() or p.is_symlink():raise RuntimeError('Destination member already exists')
    if m.isdir():p.mkdir()
    elif m.issym():
     if m.linkname!=pin['symlink_target']:raise RuntimeError('Symlink target differs')
     os.symlink(m.linkname,p)
    elif m.isfile():
     h=hashlib.sha256();size=0
     with t.extractfile(m) as src,p.open('xb') as dst:
      for b in iter(lambda:src.read(1024*1024),b''):dst.write(b);h.update(b);size+=len(b)
     if size!=pin['bytes'] or h.hexdigest()!=pin['sha256']:raise RuntimeError('Restored member hash differs')
     nfiles+=1
    else:raise RuntimeError('Unsupported source type')
   else:raise RuntimeError('Unexpected archive namespace')
   seen[m.name]=True
 if set(seen)!=set(expected['members']):raise RuntimeError('Archive member set differs')
 if entries(destination)!=sorted(paths):raise RuntimeError('Restored pathset differs')
 restored=[];inodes=set();bodybytes=0
 for r in rows:
  p=destination/r['path'];s=p.lstat()
  kind='directory' if stat.S_ISDIR(s.st_mode) else 'symlink' if stat.S_ISLNK(s.st_mode) else 'regular_file' if stat.S_ISREG(s.st_mode) else 'other'
  if kind!=r['type']:raise RuntimeError('Restored entry type differs')
  source=apply._meta(r['metadata'])[0]
  if (s.st_dev,s.st_ino)==(source['device'],source['inode']):raise RuntimeError('Restored inode aliases original')
  if kind=='regular_file':
   if s.st_nlink!=1 or (s.st_dev,s.st_ino) in inodes:raise RuntimeError('Restoration requires private regular-file inodes')
   inodes.add((s.st_dev,s.st_ino))
   if s.st_size!=r['bytes'] or digest(p)!=r['sha256']:raise RuntimeError('Whole restored body differs')
   bodybytes+=s.st_size
  elif kind=='symlink' and os.readlink(p)!=r['symlink_target']:raise RuntimeError('Restored symlink differs')
 signatures=[]
 for bundle in manifest['apps']:
  p=destination/bundle['bundle'];cmd=['/usr/bin/codesign','--verify','--deep','--strict',str(p)]
  v=subprocess.run(cmd,capture_output=True)
  d=subprocess.run(['/usr/bin/codesign','-d','--verbose=4',str(p)],capture_output=True)
  cd=next((s.split('=',1)[1] for s in d.stderr.decode().splitlines() if s.startswith('CDHash=')),None)
  if v.returncode or cd!=bundle['cdhash']:raise RuntimeError('Restored signature differs '+bundle['bundle'])
  signatures.append({'bundle':bundle['bundle'],'deep_strict_verify_rc':v.returncode,'cdhash':cd,'source_cdhash':bundle['cdhash'],'equal':True})
 # Apply metadata after all content/signature reads; directories last after child creation.
 ordered=sorted(rows,key=lambda r:(r['type']=='directory',-r['path'].count('/') if r['type']=='directory' else 0,r['path']))
 for r in ordered:
  actual=apply_row(destination/r['path'],r)
  restored.append({'path':r['path'],'type':r['type'],'metadata':actual,'body_sha256':r.get('sha256'),'all_restorable_metadata_equal':True})
 proof={'schema':1,'completed_utc':utc(),'archive_sha256':expected_sha,'source_manifest_sha256':hashlib.sha256(raw).hexdigest(),'destination':str(destination),'pass':True,'archive_only':True,'original_source_bodies_used':False,'full_member_inventory_verified':True,'member_count':len(seen),'entry_count':len(rows),'regular_files':nfiles,'regular_bytes':bodybytes,'private_regular_inodes':True,'nanosecond_birth_mtime_atime':True,'uid_gid_mode_flags_acl_opaque_xattrs_equal':True,'signatures':signatures,'no_app_launch_no_ui':True,'ctime_device_inode_blocks_not_restorable_metadata':True}
 return proof,restored

def main():
 ap=argparse.ArgumentParser();ap.add_argument('--archive',type=Path,required=True);ap.add_argument('--destination',type=Path,required=True);ap.add_argument('--archive-sha256',required=True);ap.add_argument('--members',type=Path,required=True);ap.add_argument('--proof',type=Path,required=True);ap.add_argument('--metadata-proof',type=Path);a=ap.parse_args()
 if a.proof.exists() or (a.metadata_proof and a.metadata_proof.exists()):raise RuntimeError('Proof outputs must not exist')
 proof,metadata=restore(a.archive,a.destination,a.archive_sha256,a.members);a.proof.write_text(json.dumps(proof,indent=2)+'\n')
 if a.metadata_proof:a.metadata_proof.write_text(json.dumps(metadata,indent=2)+'\n')
 print(json.dumps({k:v for k,v in proof.items() if k not in ('signatures',)}))
if __name__=='__main__':main()
