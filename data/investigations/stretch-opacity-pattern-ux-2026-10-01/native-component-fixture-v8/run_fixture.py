#!/usr/bin/env python3
"""Bounded, owned-process runner. Default is storage-only with no GUI."""
import argparse,datetime,hashlib,json,os,subprocess,time
from pathlib import Path
HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[3]
BINARY=ROOT/'.build-pattern-ui-fixture-v8/PatternComponentFixture.app/Contents/MacOS/PatternComponentFixture'
parser=argparse.ArgumentParser();parser.add_argument('--gui',action='store_true');args=parser.parse_args()
manifest=json.loads((HERE/'build-execution.json').read_text())
sha=hashlib.sha256(BINARY.read_bytes()).hexdigest()
assert manifest['exit_code']==0 and sha==manifest['binary_sha256'],'Build SHA mismatch'
runtime=HERE/'runtime';runtime.mkdir(exist_ok=True)
stop=runtime/'stop'
if stop.exists():
 dest=HERE/'__deprecated'/('stop-'+str(time.time_ns()));dest.parent.mkdir(exist_ok=True);stop.rename(dest)
run_id=datetime.datetime.now().strftime('%Y%m%dT%H%M%S')+'-'+str(os.getpid())
out=HERE/'runs'/run_id;out.mkdir(parents=True)
record={'run_id':run_id,'gui':args.gui,'binary':str(BINARY),'binary_sha256':sha,'input_manifest_sha256':hashlib.sha256((HERE/'build-execution.json').read_bytes()).hexdigest(),'private_root':str(runtime),'started_at':datetime.datetime.now().astimezone().isoformat(),'max_seconds':280}
command=[str(BINARY)]+([] if args.gui else ['--storage-check'])
with (out/'process.log').open('wb') as log:
 child=subprocess.Popen(command,cwd=ROOT,stdout=log,stderr=subprocess.STDOUT)
 record['pid']=child.pid;record['command']=command
 (out/'execution.json').write_text(json.dumps(record,indent=2)+'\n')
 print(json.dumps({'pid':child.pid,'execution':str(out/'execution.json'),'stop_file':str(stop)}),flush=True)
 try:code=child.wait(timeout=270 if args.gui else 15)
 except subprocess.TimeoutExpired:
  record['runner_timeout']=True;stop.touch()
  try:code=child.wait(timeout=3)
  except subprocess.TimeoutExpired:
   child.terminate();record['owned_pid_terminated']=True
   try:code=child.wait(timeout=3)
   except subprocess.TimeoutExpired:child.kill();record['owned_pid_killed']=True;code=child.wait(timeout=3)
record.update(exit_code=code,finished_at=datetime.datetime.now().astimezone().isoformat(),pid_exited=True)
(out/'execution.json').write_text(json.dumps(record,indent=2)+'\n')
print(json.dumps({'exit_code':code,'pid_exited':True,'execution':str(out/'execution.json')}))
raise SystemExit(code)
