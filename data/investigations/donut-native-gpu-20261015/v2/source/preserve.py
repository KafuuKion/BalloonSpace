from pathlib import Path
import json,hashlib,tarfile,subprocess,time,shutil
r=Path(__file__).resolve().parents[1];archive=r/'preservation/BalloonSpace-Donut-native-v2-operation-model-failure-20261014.tar.xz';assert not archive.exists();assert shutil.disk_usage(r).free>10*1024**3
files=[]
for p in sorted(r.rglob('*')):
 if not p.is_file():continue
 n=p.relative_to(r);parts=n.parts
 if parts[0]=='preservation' or '__pycache__' in parts or n.name=='PRESERVATION-PAYLOADS.json':continue
 if parts[:2]==('inputs','extracted'):continue
 if parts[0]=='build' and not (parts[1]=='v2-kernel-host' or parts[1]=='v2-kernel-host.dSYM'):continue
 assert not p.is_symlink();files.append(p)
pins={str(p.relative_to(r)):{'bytes':p.stat().st_size,'sha256':hashlib.sha256(p.read_bytes()).hexdigest()} for p in files};(r/'PRESERVATION-PAYLOADS.json').write_text(json.dumps(pins,sort_keys=True,indent=2)+'\n');files.append(r/'PRESERVATION-PAYLOADS.json');start=time.monotonic()
with archive.open('xb') as f:
 proc=subprocess.Popen(['xz','-9','-T1','-c'],stdin=subprocess.PIPE,stdout=f)
 try:
  with tarfile.open(fileobj=proc.stdin,mode='w|') as t:
   for p in files:t.add(p,arcname='v2/'+str(p.relative_to(r)),recursive=False)
 finally:proc.stdin.close()
 assert proc.wait(timeout=300)==0
rec={'fileName':archive.name,'bytes':archive.stat().st_size,'sha256':hashlib.sha256(archive.read_bytes()).hexdigest(),'members':len(files),'payloads':len(pins),'uncompressedPayloadBytes':sum(x['bytes'] for x in pins.values()),'xz':'-9 -T1','wallSeconds':time.monotonic()-start,'excluded':'reproducible module cache/one-block scratch and exact packet extraction; compressed packet and restore helper included','exactNativeExecutableIncluded':True,'status':'LOCAL_SEALED_AWAITING_DRIVE_VERIFICATION'};(r/'preservation/LOCAL-ARCHIVE.json').write_text(json.dumps(rec,indent=2)+'\n');print(json.dumps(rec))
