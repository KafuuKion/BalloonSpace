#!/usr/bin/env python3
import datetime,json,subprocess,sys
from pathlib import Path
HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[2]
OUT=HERE/'current-full-gradient-render'
frames=int(sys.argv[1]) if len(sys.argv)>1 else 22
name=f'bunny-ground-angle90-036-frame{frames}'
command=['/tmp/window-contact-probe-full-gradient-20260930',str(ROOT),'bunny','0.36',str(frames),str(OUT/(name+'.ndjson')),'free','90',str(1/60),'wide','0','ground','0']
utc=lambda:datetime.datetime.now(datetime.timezone.utc).isoformat()
metadata={'label':'current.v2 dirty Release enableTesting: Core solved-geometry field and full-gradient Schur, not exact 955 baseline','startedUTC':utc(),'command':command,'wallTimeLimitSeconds':30}
with (OUT/(name+'-stderr.log')).open('w') as stderr:
 child=subprocess.Popen(command,stdout=subprocess.PIPE,stderr=stderr,text=True)
 metadata['pid']=child.pid
 (OUT/(name+'-run.json')).write_text(json.dumps(metadata,indent=2)+'\n')
 try:
  child.communicate(timeout=30); metadata['status']='completed' if child.returncode==0 else 'failed'
 except subprocess.TimeoutExpired:
  child.terminate(); child.communicate(timeout=5); metadata['status']='interrupted-at-wall-time-limit'
 metadata.update(returnCode=child.returncode,finishedUTC=utc())
(OUT/(name+'-run.json')).write_text(json.dumps(metadata,indent=2)+'\n')
print(json.dumps(metadata,indent=2))
