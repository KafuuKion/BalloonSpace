from pathlib import Path
import subprocess,json,hashlib,os,time
r=Path(__file__).resolve().parents[1];env=dict(os.environ,TMPDIR=str(r/'build/tmp'));runs=[]
for f in [1,1560,1561,489,495,508,1569,1920]:
 frame=f'{f:04d}';out=r/f'results/impulses/frame-{frame}';cmd=[str(r/'build/native/impulse-fixture-consumer'),'--enable-omitted-impulse-v1',str(r),frame,str(out)];start=time.monotonic()
 with (r/f'receipts/impulse-{frame}.log').open('wb') as log: result=subprocess.run(cmd,stdout=log,stderr=subprocess.STDOUT,env=env,timeout=120)
 rec={'frame':f,'command':cmd,'timeoutSeconds':120,'exitCode':result.returncode,'wallSeconds':time.monotonic()-start,'hostSHA256':hashlib.sha256(Path(cmd[0]).read_bytes()).hexdigest(),'shaderSHA256':hashlib.sha256((r/'source/ImpulseConsumer.metal').read_bytes()).hexdigest()};runs.append(rec);print(f,result.returncode,flush=True)
 (r/'receipts/impulse-runs.json').write_text(json.dumps(runs,indent=2)+'\n')
 if result.returncode:raise SystemExit(result.returncode)
 receipt=json.loads((out/'receipt.json').read_text())
 if receipt.get('refusals',0) or receipt.get('nonfinite',0):raise SystemExit('numeric refusal')
