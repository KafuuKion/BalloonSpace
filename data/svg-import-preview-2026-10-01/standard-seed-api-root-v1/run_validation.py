from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import ast,hashlib,json,os,subprocess,sys,time
ROOT=Path(__file__).resolve().parents[3]
HERE=Path(__file__).resolve().parent
TEST=HERE/'root-reviewed-tests/test_seed_api.py'
methods=sorted(n.name for n in ast.walk(ast.parse(TEST.read_text())) if isinstance(n,ast.FunctionDef) and n.name.startswith('test_'))
OUT=HERE/'execution-v2';OUT.mkdir(exist_ok=False)
def snapshot():
    paths=list((ROOT/'scripts/ssf_standard').glob('*.py'))+[TEST,ROOT/'Sources/BalloonSpace/CustomShapeStandardMeshSeedExporter.swift']
    return {str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest() for p in paths}
before=snapshot();(OUT/'inputs-before.json').write_text(json.dumps(before,indent=2)+'\n')
env=os.environ.copy();env.update(PYTHONDONTWRITEBYTECODE='1',OPENBLAS_NUM_THREADS='1',OMP_NUM_THREADS='1',VECLIB_MAXIMUM_THREADS='1',MKL_NUM_THREADS='1')
def run(method):
    command=[sys.executable,str(TEST),'StandardSeedAPITests.'+method]
    t=time.monotonic()
    with (OUT/(method+'.log')).open('w') as f:
        try: result=subprocess.run(command,cwd=ROOT,env=env,stdout=f,stderr=subprocess.STDOUT,timeout=180);code=result.returncode
        except subprocess.TimeoutExpired: code='timeout'
    text=(OUT/(method+'.log')).read_text()
    return {'method':method,'command':command,'exitCode':code,'elapsedSeconds':time.monotonic()-t,'oneMethodExecuted':('Ran 1 test' in text and '\nOK' in text),'passed':code==0 and 'Ran 1 test' in text and '\nOK' in text}
with ThreadPoolExecutor(max_workers=9) as pool: results=list(pool.map(run,methods))
after=snapshot();(OUT/'inputs-after.json').write_text(json.dumps(after,indent=2)+'\n')
summary={'methodCount':len(methods),'workers':9,'blasThreadsPerProcess':1,'inputsUnchanged':before==after,'appStarted':False,'physicsIntegration':False,'results':results,'passed':before==after and len(methods)==20 and all(r['passed'] for r in results)}
(OUT/'summary.json').write_text(json.dumps(summary,indent=2)+'\n')
print(json.dumps({'methods':len(methods),'passed':summary['passed'],'failed':[r['method'] for r in results if not r['passed']]}),flush=True)
raise SystemExit(0 if summary['passed'] else 1)
