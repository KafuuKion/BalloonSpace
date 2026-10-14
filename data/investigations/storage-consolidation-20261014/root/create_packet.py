#!/usr/bin/env python3
"""Create a scoped, content-manifested xz -9 packet from explicit project files."""
from pathlib import Path
import sys,tarfile,subprocess,hashlib,json,io,os,stat,time
ROOT=Path(__file__).resolve().parents[4]
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(8*1024**2),b''):h.update(b)
 return h.hexdigest()
def create(output,paths,scope):
 output=Path(output);output.parent.mkdir(parents=True,exist_ok=True);assert not output.exists()
 entries=[]
 for name in sorted(set(paths)):
  p=ROOT/name;s=p.lstat();assert stat.S_ISREG(s.st_mode),p
  entries.append({'path':name,'bytes':s.st_size,'mode':stat.S_IMODE(s.st_mode),'sha256':sha(p)})
 v=os.statvfs(ROOT);assert v.f_bavail*v.f_frsize-sum(e['bytes'] for e in entries)*2>10*1024**3
 data=json.dumps({'schema':1,'scope':scope,'created_at':time.time(),'files':entries},indent=2).encode()
 with output.open('xb') as dest:
  proc=subprocess.Popen(['/opt/homebrew/bin/xz','-9','-T1','-c'],stdin=subprocess.PIPE,stdout=dest)
  with tarfile.open(fileobj=proc.stdin,mode='w|',format=tarfile.PAX_FORMAT) as t:
   for e in entries:t.add(ROOT/e['path'],arcname=e['path'],recursive=False)
   m=tarfile.TarInfo('PACKET-MANIFEST.json');m.size=len(data);m.mode=0o644;m.mtime=int(time.time());t.addfile(m,io.BytesIO(data))
  proc.stdin.close();assert proc.wait()==0
 return {'archive':str(output),'sha256':sha(output),'bytes':output.stat().st_size,'files':len(entries),'source_logical_bytes':sum(e['bytes'] for e in entries),'scope':scope}
if __name__=='__main__':
 config=json.loads(Path(sys.argv[1]).read_text());print(json.dumps(create(config['output'],config['paths'],config['scope']),indent=2))
