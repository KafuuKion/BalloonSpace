from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import subprocess,json,time,hashlib
ROOT=Path(__file__).resolve().parents[3];HERE=Path(__file__).resolve().parent
CACHE=ROOT/'.build/standard-seed-integration-fixture-v7';OUT=HERE/'swift-decode-v2';OUT.mkdir(exist_ok=False);exe=CACHE/'seed-fixture'
kinds=['rectangleSingleRegion','rectangleWithHole','rectangleTwoRegions','rectangleAutomaticRegions','rectangleAutomaticRegionsWithHole']
def run(kind):
 cmd=[str(exe),'--decode',str(CACHE/'generated'/(kind+'.balloonmesh')),str(CACHE/'generated'/(kind+'.sidecar.json'))];t=time.monotonic();p=subprocess.run(cmd,cwd=ROOT,capture_output=True,timeout=60);(OUT/(kind+'.stdout.json')).write_bytes(p.stdout);(OUT/(kind+'.stderr.log')).write_bytes(p.stderr)
 d=json.loads(p.stdout) if p.returncode==0 else {};seed=json.loads((HERE/'execution-v7/seeds'/(kind+'.seed.json')).read_text());ok=p.returncode==0 and d['certification']=='unverified' and d['vertexCount']==seed['vertexCount'] and d['shape']==seed['source']['shapeID'] and d['loopCount']==len(seed['loops']) and d['areaTableCount']==len(seed['regionOrder']) and d['restEdgeLengthCount']==seed['vertexCount'] and d['seedMetadata']['inputSHA256']==hashlib.sha256((HERE/'execution-v7/seeds'/(kind+'.seed.json')).read_bytes()).hexdigest();return {'kind':kind,'command':cmd,'exitCode':p.returncode,'elapsedSeconds':time.monotonic()-t,'schemaDecodeOnly':True,'passed':ok}
with ThreadPoolExecutor(max_workers=5) as pool:results=list(pool.map(run,kinds))
summary={'appStarted':False,'physicsIntegrationSteps':0,'executableSHA256':hashlib.sha256(exe.read_bytes()).hexdigest(),'workers':5,'results':results,'passed':all(r['passed'] for r in results)};(OUT/'summary.json').write_text(json.dumps(summary,indent=2)+'\n');print(json.dumps({'cases':len(results),'passed':summary['passed']}));raise SystemExit(0 if summary['passed'] else 1)
