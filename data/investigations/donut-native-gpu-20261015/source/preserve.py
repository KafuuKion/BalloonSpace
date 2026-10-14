from pathlib import Path
import json,hashlib,tarfile,subprocess,time,shutil
r=Path(__file__).resolve().parents[1];dest=r/'preservation/BalloonSpace-Donut-native-current-fixture-metal-v1-20261014.tar.xz'
assert not dest.exists();assert shutil.disk_usage(r).free>5*1024**3+2*768*1024**2
files=[]
for p in sorted(r.rglob('*')):
 if not p.is_file():continue
 rel=p.relative_to(r);parts=rel.parts
 if parts[0] in ['build','preservation'] or '__pycache__' in parts:continue
 if parts[:2]==('inputs','extracted'):continue
 if rel.name=='PRESERVATION-PAYLOADS.json':continue
 assert not p.is_symlink()
 files.append(p)
pins={str(p.relative_to(r)):{'bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()} for p in files}
(r/'PRESERVATION-PAYLOADS.json').write_text(json.dumps(pins,sort_keys=True,indent=2)+'\n');files.append(r/'PRESERVATION-PAYLOADS.json')
start=time.monotonic()
with dest.open('xb') as target:
 proc=subprocess.Popen(['xz','-9','-T1','-c'],stdin=subprocess.PIPE,stdout=target)
 try:
  with tarfile.open(fileobj=proc.stdin,mode='w|') as t:
   for p in files:t.add(p,arcname=r.name+'/'+str(p.relative_to(r)),recursive=False)
 finally:proc.stdin.close()
 assert proc.wait(timeout=300)==0
rec={'archive':dest.name,'bytes':dest.stat().st_size,'sha256':hashlib.sha256(dest.read_bytes()).hexdigest(),'members':len(files),'payloads':len(pins),'uncompressedPayloadBytes':sum(x['bytes'] for x in pins.values()),'xz':'-9 -T1','wallSeconds':time.monotonic()-start,'excluded':'reproducible build cache and original extracted handoff (exact compressed input included, restore_input.py verifies295members294pins)','status':'LOCAL_SEALED_NOT_YET_DRIVE_VERIFIED'}
(r/'preservation/LOCAL-ARCHIVE.json').write_text(json.dumps(rec,indent=2)+'\n');print(json.dumps(rec))
