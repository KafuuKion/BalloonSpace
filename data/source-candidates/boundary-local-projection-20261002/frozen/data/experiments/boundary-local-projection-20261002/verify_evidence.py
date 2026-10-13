#!/usr/bin/env python3
"""Verify frozen source hashes, raw trace continuity, frame endpoints, and timing catalog."""
import datetime, hashlib, json, math, pathlib, struct, subprocess
p=pathlib.Path(__file__).resolve().parent
root=p.parents[2]
def digest(path): return hashlib.sha256(path.read_bytes()).hexdigest()
def stats(values):
 values=sorted(values)
 return dict(samples=len(values),meanMS=sum(values)/len(values)*1000,p95MS=values[math.ceil(.95*len(values))-1]*1000,maxMS=max(values)*1000)
manifest=json.loads((p/'final-source-inputs.json').read_text())
checks={name:digest(root/name)==sha for name,sha in manifest['sourceSHA256'].items()}
assert all(checks.values()),checks
runs={}
for path in sorted((p/'raw').glob('*.ndjson')):
 rows=[json.loads(line) for line in path.read_text().splitlines()]
 frames=[r for r in rows if r['kind']=='frame']
 attempts=[r for r in rows if r['kind'] in ('frame','failure')]
 rejected=[r for r in rows if r['kind']=='failure']
 execution=json.loads((p/(path.stem+'-execution.json')).read_text())
 runs[path.stem]={'requestedFrames':rows[0]['frames'],'acceptedFrames':len(frames),'rejections':len(rejected),
 'exit':execution['exit'],'acceptedTiming':stats([r['seconds'] for r in frames]),
 'allAttemptedTiming':stats([r['seconds'] for r in attempts]),
 'over300msAttempts':sum(r['seconds']>.300 for r in attempts),'rawSHA256':digest(path),
 'atomicFailures':[{k:r.get(k,'not logged in this early version') for k in ('frame','atomicPositions','atomicVelocities','atomicTime')} for r in rejected]}
 trace=pathlib.Path(str(path)+'.path')
 if trace.exists():
  data=trace.read_bytes();offset=0;previous=rows[0]['positions'];records=0;nodes=0
  while offset<len(data):
   frame,count,n=struct.unpack_from('<QII',data,offset);offset+=16
   states=[]
   for _ in range(count):
    state=[list(struct.unpack_from('<dd',data,offset+16*i)) for i in range(n)]
    offset+=16*n;states.append(state)
   assert frame==records and states and states[0]==previous, (path.name,frame,'discontinuous initial state')
   assert states[-1]==frames[frame]['positions'],(path.name,frame,'frame endpoint mismatch')
   previous=states[-1];records+=1;nodes+=count
  assert records==len(frames) and offset==len(data)
  runs[path.stem]['traceIntegrity']={'frames':records,'nodes':nodes,'frameContinuity':'exact Float64 equality',
   'headerAndFrameEndpointMatch':True,'traceSHA256':digest(trace)}
result={'createdUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),
 'sourceSHA256Checks':checks,'runs':runs,'percentile':'nearest rank ceil(0.95*n)-1; accepted and rejected calls separately identified',
 'timeScope':'entire physics step/frame call including atomic rollback; diagnostic JSON, minimum-gap reporting, disk synchronization, rendering and setup excluded'}
(p/'verified-evidence.json').write_text(json.dumps(result,indent=2)+'\n')
print(json.dumps({'sourceFiles':len(checks),'runs':len(runs),'traces':sum('traceIntegrity' in r for r in runs.values()),'status':'pass'}))
