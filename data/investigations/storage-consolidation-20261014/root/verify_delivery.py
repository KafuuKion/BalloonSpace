#!/usr/bin/env python3
"""Verify a portable delivery archive and really restore it into a new directory."""
from pathlib import Path
import json,tarfile,hashlib,subprocess,os,sys,stat
GIB=1024**3
def sha(path):
 h=hashlib.sha256()
 with Path(path).open('rb') as f:
  for b in iter(lambda:f.read(8*1024**2),b''):h.update(b)
 return h.hexdigest()
def verify(archive,destination):
 archive=Path(archive);out=Path(destination);assert not out.exists();out.mkdir(parents=True)
 subprocess.run(['/opt/homebrew/bin/xz','-t',str(archive)],check=True)
 with tarfile.open(archive) as t:
  members=t.getmembers(); names=[m.name for m in members];assert len(names)==len(set(names))
  manifest=json.load(t.extractfile('PACKET-MANIFEST.json'));expected={x['path']:x for x in manifest['files']}
  assert set(names)==set(expected)|{'PACKET-MANIFEST.json'}
  needed=sum(x['bytes'] for x in expected.values());v=os.statvfs(out)
  assert v.f_bavail*v.f_frsize-needed>10*GIB,'disk reserve'
  for m in members:
   assert m.isfile() and not Path(m.name).is_absolute() and '..' not in Path(m.name).parts
   if m.name!='PACKET-MANIFEST.json':
    e=expected[m.name];assert m.size==e['bytes'] and m.mode==e['mode'] and e['mode']&~0o777==0;h=hashlib.sha256()
    s=t.extractfile(m)
    for b in iter(lambda:s.read(8*1024**2),b''):h.update(b)
    assert h.hexdigest()==e['sha256'],m.name
  t.extractall(out,filter='data')
 for name,e in expected.items():
  p=out/name;assert p.is_file() and not p.is_symlink() and p.stat().st_size==e['bytes'] and sha(p)==e['sha256'],name
  # tarfile's safe data filter temporarily grants owner write; restore exact safe ordinary bits.
  os.chmod(p,e['mode'],follow_symlinks=False)
  assert stat.S_IMODE(p.stat().st_mode)==e['mode'],name
 return {'archive':str(archive),'sha256':sha(archive),'bytes':archive.stat().st_size,'member_count':len(names),'full_inventory':True,'all_member_hashes':True,'actual_full_restore':True,'actual_restored_modes_verified':True,'restored_bytes':needed,'destination':str(out),'scope':'Portable content/mode archive, not a full project Git/worktree/GitAI service backup'}
if __name__=='__main__':print(json.dumps(verify(*sys.argv[1:]),indent=2))
