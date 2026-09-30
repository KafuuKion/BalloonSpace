#!/usr/bin/env python3
"""Read-only native metrics; callback FPS and solver elapsed do not establish displayed motion FPS."""
import argparse, datetime, json, subprocess, time
from pathlib import Path
parser=argparse.ArgumentParser()
parser.add_argument('--out',type=Path,required=True)
parser.add_argument('--revision',required=True)
parser.add_argument('--samples',type=int,default=48)
parser.add_argument('--interval',type=float,default=.25)
a=parser.parse_args()
root=Path(__file__).resolve().parents[3]
ctl=root/'build/BalloonSpace-2.0.0.app/Contents/MacOS/balloonctl'
a.out.mkdir(parents=True,exist_ok=True)
p=a.out/'records.ndjson'
if p.exists(): raise SystemExit('Refusing to overwrite existing evidence')
utc=lambda:datetime.datetime.now(datetime.timezone.utc).isoformat()
metadata={'revision':a.revision,'startedUTC':utc(),'samples':a.samples,'intervalSeconds':a.interval,'readOnly':True,'screenCapture':False,'nativeCollisionVerified':False,'motionFPSVerified':False}
(a.out/'metadata.json').write_text(json.dumps(metadata,indent=2)+'\n')
with p.open('w') as f:
 for i in range(a.samples):
  started=time.monotonic();r={'index':i,'startedUTC':utc(),'commands':{}}
  commands=['ping','metrics','list']+(['settings.get','windows','displays','retreat'] if i==0 else [])
  for c in commands:
   cmd=[str(ctl),c,'--raw']+(['--write','false'] if c in ['displays','retreat'] else [])
   t=time.monotonic()
   try:
    q=subprocess.run(cmd,text=True,capture_output=True,timeout=8)
    item={'exit':q.returncode,'stdout':q.stdout,'stderr':q.stderr,'wallSeconds':time.monotonic()-t}
    try:item['json']=json.loads(q.stdout)
    except ValueError:pass
   except subprocess.TimeoutExpired:item={'timeout':True,'wallSeconds':time.monotonic()-t}
   r['commands'][c]=item
  r['finishedUTC']=utc();r['wallSeconds']=time.monotonic()-started
  f.write(json.dumps(r,ensure_ascii=False)+'\n');f.flush()
  time.sleep(max(0,a.interval-(time.monotonic()-started)))
metadata['finishedUTC']=utc();(a.out/'metadata.json').write_text(json.dumps(metadata,indent=2)+'\n')
print(json.dumps(metadata))
