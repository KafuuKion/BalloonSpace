"""Verify every preserved member before optional safe extraction to a new directory."""
from pathlib import Path
import sys,tarfile,json,hashlib
archive=Path(sys.argv[1]);dest=Path(sys.argv[2]) if len(sys.argv)>2 else None
if dest is not None:assert not dest.exists(),'destination must not exist'
with tarfile.open(archive) as t:
 members=t.getmembers();names=[m.name for m in members];assert len(names)==len(set(names))
 for m in members:
  p=Path(m.name);assert not p.is_absolute() and '..' not in p.parts and m.isfile(),m.name
 root=names[0].split('/')[0];mp=root+'/PRESERVATION-PAYLOADS.json';pins=json.load(t.extractfile(mp))
 assert set(names)=={mp}|{root+'/'+n for n in pins},'member census mismatch'
 total=0
 for n,v in pins.items():
  member=t.getmember(root+'/'+n);h=hashlib.sha256();size=0
  with t.extractfile(member) as f:
   for b in iter(lambda:f.read(1024*1024),b''):h.update(b);size+=len(b)
  assert size==v['bytes'] and h.hexdigest()==v['sha256'],n;total+=size
 assert total<768*1024**2,'task output budget'
 if dest is not None:t.extractall(dest,filter='data')
 print(json.dumps({'verified':True,'members':len(names),'payloads':len(pins),'uncompressedPayloadBytes':total,'extracted':str(dest) if dest else False}))
