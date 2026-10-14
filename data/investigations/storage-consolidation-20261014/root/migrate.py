#!/usr/bin/env python3
"""Task-scoped same-volume conservation utility; no deletion or overwrite."""
from pathlib import Path
import os,sys,json,hashlib,stat,time
BASE=Path('~/Documents/Dev/BalloonSpace')
REPORT=BASE/'data/investigations/storage-consolidation-20261014/root'
def reserve_bytes():
 # This utility is task-scoped. The default remains10GiB; the temporary
 # explicit human authorization is active only through this separate policy.
 policy=REPORT/'temporary-storage-policy.json'
 if policy.is_file():
  p=json.loads(policy.read_text())
  if p.get('active') is True:
   auth=REPORT/'user-release-space-approval-20261014.json'
   assert digest(auth)==p['authorization_sha256']
   assert p['minimum_free_bytes']>=5*1024**3+512*1024**2
   return p['minimum_free_bytes']
 return 10*1024**3
def digest(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(8*1024*1024),b''):h.update(b)
 return h.hexdigest()
def manifest(root):
 out=[]
 def visit(p):
  s=p.lstat(); row={'path':'.' if p==root else str(p.relative_to(root)),'mode':stat.S_IMODE(s.st_mode),'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'dev':s.st_dev,'inode':s.st_ino}
  if stat.S_ISLNK(s.st_mode):row.update(type='link',target=os.readlink(p))
  elif stat.S_ISREG(s.st_mode):row.update(type='file',bytes=s.st_size,sha256=digest(p))
  elif stat.S_ISDIR(s.st_mode):row.update(type='dir')
  elif stat.S_ISFIFO(s.st_mode):row.update(type='fifo')
  elif stat.S_ISSOCK(s.st_mode):row.update(type='socket')
  elif stat.S_ISCHR(s.st_mode):row.update(type='character',rdev=s.st_rdev)
  elif stat.S_ISBLK(s.st_mode):row.update(type='block',rdev=s.st_rdev)
  else:raise ValueError(f'Unsupported entry {p}')
  out.append(row)
  if row['type']=='dir':
   for q in sorted(p.iterdir()):visit(q)
 visit(root);return out
def move(src,dst,label):
 src=Path(src);dst=Path(dst)
 assert src.exists() or src.is_symlink(),src
 assert not dst.exists() and not dst.is_symlink(),dst
 assert os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize>reserve_bytes(),'reserve'
 dst.parent.mkdir(parents=True,exist_ok=True)
 assert src.stat().st_dev==dst.parent.stat().st_dev,'same volume only'
 before=manifest(src)
 receipt={'label':label,'old':str(src),'new':str(dst),'before':before,'started_at':time.time(),'state':'preflight'}
 f=REPORT/(label+'.json');f.write_text(json.dumps(receipt,indent=2))
 os.rename(src,dst)
 after=manifest(dst)
 # directory mtime of root may be filesystem-specific; compare all original members and file bytes.
 comparable=lambda rs:[{k:v for k,v in r.items() if k!='mtime_ns' or r['type']!='dir'} for r in rs]
 assert comparable(before)==comparable(after),'conservation mismatch'
 receipt.update(after=after,state='verified',completed_at=time.time(),logical_bytes=sum(r.get('bytes',0) for r in before),files=sum(r['type']=='file' for r in before),same_volume=True)
 f.write_text(json.dumps(receipt,indent=2))
 print(json.dumps({'label':label,'files':receipt['files'],'bytes':receipt['logical_bytes'],'verified':True}),flush=True)
if __name__=='__main__': move(*sys.argv[1:])
