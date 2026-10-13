#!/usr/bin/env python3
import datetime, hashlib, json, os, pathlib, subprocess, sys, time

root = pathlib.Path(__file__).resolve().parents[3]
evidence = pathlib.Path(__file__).resolve().parent
scene = sys.argv[1]
tag = sys.argv[2]
frames = int(sys.argv[3]) if len(sys.argv) > 3 else (32 if 'chain' in scene else 600)
out = evidence / 'raw' / (tag + '.ndjson')
if out.exists():
    raise SystemExit('Refusing to overwrite raw run: ' + str(out))
binary = pathlib.Path('/tmp/boundary-projection-build/release/boundaryprobe')
command = [str(binary), str(root), scene, str(out), str(frames)]
record = {'command': command, 'cwd': str(root), 'startedUTC': datetime.datetime.now(datetime.timezone.utc).isoformat(),
          'basecommit': subprocess.check_output(['git', 'rev-parse', 'HEAD'], cwd=root, text=True).strip(),
          'executableSHA256': hashlib.sha256(binary.read_bytes()).hexdigest(),
          'prototypeSHA256': hashlib.sha256((root/'Sources/BalloonWorld2/BoundaryProjectionPrototype.swift').read_bytes()).hexdigest(),
          'environment': {'VECLIB_MAXIMUM_THREADS': '1', 'BP_TRACE': os.environ.get('BP_TRACE','0')}, 'timeoutSeconds': 300}
for name, cmd in [('processes', ['ps','-axo','pid,pcpu,rss,comm']), ('memory', ['vm_stat']), ('load', ['uptime'])]:
    p = subprocess.run(cmd, capture_output=True, text=True)
    record[name] = {'command': cmd, 'exit': p.returncode, 'stdout': p.stdout, 'stderr': p.stderr}
start = time.monotonic()
env = dict(os.environ, VECLIB_MAXIMUM_THREADS='1')
try:
    with (evidence/'raw'/(tag+'.stdout')).open('w') as stdout, (evidence/'raw'/(tag+'.stderr')).open('w') as stderr:
        p = subprocess.run(command, cwd=root, env=env, stdout=stdout, stderr=stderr, timeout=300)
    record['exit'] = p.returncode
except subprocess.TimeoutExpired:
    record['exit'] = 'timeout'; record['interrupted'] = True
record['elapsedSeconds'] = time.monotonic()-start
record['finishedUTC'] = datetime.datetime.now(datetime.timezone.utc).isoformat()
rows = [json.loads(x) for x in out.read_text().splitlines()] if out.exists() else []
completed = [r for r in rows if r['kind']=='frame']
failed = [r for r in rows if r['kind']=='failure']
record['acceptedFrames'] = len(completed)
record['failure'] = [{k:v for k,v in r.items() if k not in ('positions','candidate','origin')} for r in failed]
if completed:
    values = sorted(r['seconds'] for r in completed)
    record['frameMeanMS'] = sum(values)/len(values)*1000
    record['frameP95MS'] = values[min(len(values)-1,int(0.95*len(values)))]*1000
    record['frameMaxMS'] = max(values)*1000
(evidence/(tag+'-execution.json')).write_text(json.dumps(record,indent=2)+'\n')
print(json.dumps({k:v for k,v in record.items() if k not in ('processes','memory','load')},indent=2))
raise SystemExit(0 if record['exit']==0 else 2)
