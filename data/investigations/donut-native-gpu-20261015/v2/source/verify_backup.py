from pathlib import Path
import sys,json,tarfile,hashlib
archive=Path(sys.argv[1]);dest=Path(sys.argv[2]) if len(sys.argv)>2 else None
if dest:assert not dest.exists(),'refuse existing destination'
with tarfile.open(archive) as t:
 ms=t.getmembers();names=[m.name for m in ms];assert len(names)==len(set(names))
 for m in ms:assert m.isfile() and not Path(m.name).is_absolute() and '..' not in Path(m.name).parts
 pins=json.load(t.extractfile('v2/PRESERVATION-PAYLOADS.json'));assert set(names)=={'v2/PRESERVATION-PAYLOADS.json'}|{'v2/'+n for n in pins}
 for n,p in pins.items():
  with t.extractfile('v2/'+n) as f:
   h=hashlib.sha256();size=0
   for b in iter(lambda:f.read(1024*1024),b''):h.update(b);size+=len(b)
  assert size==p['bytes'] and h.hexdigest()==p['sha256'],n
 if dest:t.extractall(dest,filter='data')
 print(json.dumps({'verified':True,'members':len(ms),'payloads':len(pins),'extracted':str(dest) if dest else False}))
