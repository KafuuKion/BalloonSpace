#!/usr/bin/env python3
"""One serial run, 10s hard wall limit, saving partial frames and child PID."""
import datetime,hashlib,json,subprocess,sys,os
from pathlib import Path
HERE=Path(__file__).resolve().parent; ROOT=HERE.parents[2]
if len(sys.argv) < 2: raise SystemExit('explicit existing version label required')
label=sys.argv[1]
if not label.replace('-','').replace('_','').isalnum(): raise SystemExit('invalid label')
OUT=HERE/'four-ball-collision'/label
build=json.loads((OUT/'build.json').read_text())
if build.get('returnCode') != 0: raise SystemExit('compile did not succeed')
binary=Path(build['binary'])
if build.get('binarySHA256') and hashlib.sha256(binary.read_bytes()).hexdigest() != build['binarySHA256']: raise SystemExit('binary hash changed')
frames=int(sys.argv[2]) if len(sys.argv)>2 else 12
speed=float(sys.argv[3]) if len(sys.argv)>3 else .36
parallelism=int(sys.argv[4]) if len(sys.argv)>4 else 1
if not 1 <= parallelism <= 8: raise SystemExit("island parallelism must be 1...8")
settings=ROOT/'data/investigations/startup-2026-09-30/build3-user-feedback/external-round-1/settings.json'
name=f'grab-chain-{frames}-frames-{speed:g}mps' + (f"-cap{parallelism}" if parallelism != 1 else "")
if any((OUT/(name+suffix)).exists() for suffix in ('.ndjson','-stderr.log','-run.json')): raise SystemExit('raw evidence already exists; choose a new label or input name')
command=[build['binary'],str(ROOT),str(settings),str(OUT/(name+'.ndjson')),str(frames),str(speed),'9',str(parallelism)]
utc=lambda:datetime.datetime.now(datetime.timezone.utc).isoformat()
metadata={'label':label,'configuredIslandParallelism':parallelism,'environment':{key:os.environ.get(key,'unset') for key in ('VECLIB_MAXIMUM_THREADS','BALLOON_SPARSE_BACKEND')},'sourceBuild':'build.json','startedUTC':utc(),'command':command,'scope':'Synthetic pressure chain, not a native recording replay','hardWallTimeLimitSeconds':10,'settingsSHA256':hashlib.sha256(settings.read_bytes()).hexdigest(),'timingMetric':'DispatchTime monotonic wall elapsed, not CPU time'}
with (OUT/(name+'-stderr.log')).open('x') as stderr:
 child=subprocess.Popen(command,stdout=subprocess.PIPE,stderr=stderr,text=True)
 metadata['pid']=child.pid; (OUT/(name+'-run.json')).write_text(json.dumps(metadata,indent=2)+'\n')
 try:
  child.communicate(timeout=10); metadata['status']='completed' if child.returncode==0 else 'failed'
 except subprocess.TimeoutExpired:
  child.terminate(); child.communicate(timeout=2); metadata['status']='interrupted-at-hard-wall-limit; final release state may be unavailable'
 metadata.update(returnCode=child.returncode,finishedUTC=utc())
(OUT/(name+'-run.json')).write_text(json.dumps(metadata,indent=2)+'\n'); print(json.dumps(metadata,indent=2))
