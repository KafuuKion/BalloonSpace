from pathlib import Path
import json,subprocess,hashlib,time,os,sys
r=Path(__file__).resolve().parents[1];p=r/'prepared/current-v1-final';receipt=json.loads((p/'receipt.json').read_text()); pins={x['frame']:x['manifestSHA256'] for x in receipt['frames']}
(r/'results/native').mkdir(parents=True,exist_ok=True)
env=dict(os.environ,TMPDIR=str(r/'build/tmp'))
frames=list(map(int,sys.argv[1:])) or [1,1560,1561,489,495,508,1569,1920]
for f in frames:
 cmd=[str(r/'build/native/current-fixture-consumer'),'--enable-current-chart-fixture-metal-v1',str(p/f'frame-{f:04d}'),str(r/'source/CurrentConsumer.metal'),str(r/f'results/native/frame-{f:04d}'),pins[f]]
 t=time.monotonic();rec={'command':cmd,'timeoutSeconds':120,'hostSHA256':hashlib.sha256(Path(cmd[0]).read_bytes()).hexdigest(),'shaderSHA256':hashlib.sha256((r/'source/CurrentConsumer.metal').read_bytes()).hexdigest()}
 with (r/f'receipts/native-gpu-frame-{f:04d}.log').open('wb') as log:
  try:ret=subprocess.run(cmd,stdout=log,stderr=subprocess.STDOUT,timeout=120,env=env);rec['exitCode']=ret.returncode
  except subprocess.TimeoutExpired:rec['exitCode']=-1;rec['timedOut']=True
 rec['wallSeconds']=time.monotonic()-t;(r/f'receipts/native-gpu-frame-{f:04d}.json').write_text(json.dumps(rec,indent=2)+'\n');print(f,rec['exitCode'],rec['wallSeconds'],flush=True)
 if rec['exitCode']:sys.exit(rec['exitCode'])
