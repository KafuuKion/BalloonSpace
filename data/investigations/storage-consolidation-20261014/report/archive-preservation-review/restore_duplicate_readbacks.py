#!/usr/bin/env python3
"""Full-restore retained C1 readback archives in <=200MiB extraction chunks."""
import hashlib, json, tarfile
from pathlib import Path, PurePosixPath
BASE=Path.cwd()
OUT=BASE/'data/investigations/storage-consolidation-20261014/root/restoration/notes-c1-fullrestore-review-20261014'
OUT.mkdir(parents=True,exist_ok=False)
inputs=[
 ('native','data/exports/quota-window-20261013/notes-c1-native-acceptance/BalloonSpace-Notes-C1-native-acceptance-r26-r27-20261013.tar.xz'),
 ('legacy','data/exports/quota-window-20261013/notes-c1-native-acceptance/Notes-r18-r25-preserved-native-delta-20261013.tar.xz')]
report=[]
for label,rel in inputs:
 archive=BASE/rel; root=OUT/label;root.mkdir()
 with tarfile.open(archive,'r:xz') as tf:
  members=tf.getmembers();seen=set()
  for m in members:
   p=PurePosixPath(m.name)
   assert not p.is_absolute() and '..' not in p.parts and m.name not in seen,(label,m.name)
   seen.add(m.name)
   if m.issym() or m.islnk():
    link=PurePosixPath(m.linkname)
    assert not link.is_absolute() and '..' not in link.parts,(label,m.name,m.linkname)
   assert m.isfile() or m.isdir() or m.issym() or m.islnk(),(label,m.name,m.type)
  groups=[];cur=[];size=0;limit=200*1024**2
  for m in members:
   ms=m.size if m.isfile() else 0
   if cur and size+ms>limit: groups.append(cur);cur=[];size=0
   assert ms<=limit,(m.name,ms)
   cur.append(m);size+=ms
  if cur:groups.append(cur)
  for group in groups:
   tf.extractall(root,members=group,filter='data')
  checked=[]
  for m in members:
   p=root/m.name
   if m.isfile():
    h=hashlib.sha256()
    with p.open('rb') as f:
     for b in iter(lambda:f.read(8*1024*1024),b''):h.update(b)
    assert p.stat().st_size==m.size and h.hexdigest()==hashlib.sha256(tf.extractfile(m).read()).hexdigest(),m.name
    checked.append(m.name)
   elif m.issym(): assert p.is_symlink() and p.readlink().as_posix()==m.linkname,m.name
   elif m.islnk(): assert p.exists(),m.name
   else: assert p.is_dir(),m.name
  report.append({'label':label,'archive':rel,'sha256':hashlib.sha256(archive.read_bytes()).hexdigest(),'archive_bytes':archive.stat().st_size,'member_count':len(members),'logical_bytes':sum(m.size for m in members if m.isfile()),'restore_chunks':len(groups),'chunk_limit_bytes':limit,'all_members_restored_and_verified':True,'regular_file_count':len(checked)})
(OUT/'restore-proof.json').write_text(json.dumps(report,indent=2)+'\n')
print(json.dumps(report,indent=2))
