from pathlib import Path
from concurrent.futures import ThreadPoolExecutor
import hashlib,json,os,subprocess,sys,time
ROOT=Path(__file__).resolve().parents[4];HERE=Path(__file__).resolve().parent
if len(sys.argv)>1 and sys.argv[1]=='--worker':
 sys.path.insert(0,str(ROOT))
 from scripts.ssf_standard.seed_api import generate_standard_seed
 from scripts.ssf_standard.api import ResourceLimits
 from scripts.ssf_standard.recipe import RECIPE_ID,CANONICAL_PARAMS
 from scripts.ssf_standard import ssf_generator_rn3 as kernel
 kind=sys.argv[2];out=Path(sys.argv[3]);seedpath=HERE/'execution-v7/seeds'/(kind+'.seed.json');b=seedpath.read_bytes();seed=json.loads(b)
 limits=ResourceLimits(max_input_bytes=8000000,max_boundary_vertices=4096,max_interior_vertices=12000,max_triangles=24000,max_weight_entries=10000000,max_dense_weight_cells=10000000,max_bem_panels=4096,max_regions=32)
 t=time.monotonic();result=generate_standard_seed(b,expected_input_sha256=hashlib.sha256(b).hexdigest(),source_id=seed['source']['sourceID'],recipe_id=RECIPE_ID,params=CANONICAL_PARAMS,limits=limits);elapsed=time.monotonic()-t
 (out/(kind+'.balloonmesh')).write_bytes(result.mesh_bytes);(out/(kind+'.sidecar.json')).write_bytes(result.sidecar_bytes)
 raw={k:seed[k] for k in ('vertexCount','loops','nozzle','chambers','throats','interior')};raw.update(keyframes={'standard':seed['standard']},lambdaMax=seed['material']['lambdaMax'],unstretchedEdgeLength=seed['compiledRestEdgeLength'],schema='balloonmesh/1.1',shape=seed['source']['shapeID'],sourceSHA256=seed['source']['sourceSHA256'],units='meters',areaTables=[{'regionName':n} for n in seed['regionOrder']])
 direct,sc,_=kernel.generate(raw,seed['source']['sourceID'],dict(CANONICAL_PARAMS));directbytes=json.dumps(direct,separators=(',',':'),allow_nan=False).encode();actualsc=json.loads(result.sidecar_bytes);metadata=actualsc.pop('standardSeed');directsc=json.loads(json.dumps(sc,default=float,allow_nan=False))
 assert result.status=='generatedUncertified' and directbytes==result.mesh_bytes and actualsc==directsc
 assert metadata['inputSHA256']==hashlib.sha256(b).hexdigest() and metadata['source']==seed['source'] and metadata['material']==seed['material']
 a=json.loads(result.mesh_bytes);assert set(a['keyframes'])=={'standard','deflated','max'} and a['keyframes']['standard']==seed['standard'];assert len(a['maxNeckDisplacement'])==seed['vertexCount'];assert all(len(r['values'])==65 for r in a['areaTables']);assert len(a['unstretchedEdgeLength'])==seed['vertexCount']
 record={'kind':kind,'status':result.status,'generationElapsedSeconds':elapsed,'meshBytes':len(result.mesh_bytes),'meshSHA256':hashlib.sha256(result.mesh_bytes).hexdigest(),'sidecarSHA256':hashlib.sha256(result.sidecar_bytes).hexdigest(),'boundaryVertices':seed['vertexCount'],'holeCount':len(seed['loops'])-1,'regionCount':len(seed['regionOrder']),'kernelMeshBytesEqual':True,'kernelSidecarValuesEqual':True,'sourceMaterialBindingEqual':True,'standardCoordinatesUnchanged':True,'areaSamplesPerRegion':65,'appStarted':False,'physicsIntegrationSteps':0,'passed':True}
 (out/(kind+'.result.json')).write_text(json.dumps(record,indent=2)+'\n');print(json.dumps(record));sys.exit(0)
OUT=HERE/'python-execution-v4';OUT.mkdir(exist_ok=False)
CACHE=ROOT/'.build/standard-seed-integration-fixture-v7/generated';CACHE.mkdir(exist_ok=False)
paths=list((ROOT/'scripts/ssf_standard').glob('*.py'))+list((HERE/'execution-v7/seeds').glob('*'));before={str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest() for p in paths};(OUT/'inputs-before.json').write_text(json.dumps(before,indent=2)+'\n')
env=os.environ.copy();env.update(PYTHONDONTWRITEBYTECODE='1',OPENBLAS_NUM_THREADS='1',OMP_NUM_THREADS='1',VECLIB_MAXIMUM_THREADS='1',MKL_NUM_THREADS='1')
kinds=['rectangleSingleRegion','rectangleWithHole','rectangleTwoRegions','rectangleAutomaticRegions','rectangleAutomaticRegionsWithHole']
def run(kind):
 cmd=[sys.executable,str(Path(__file__).resolve()),'--worker',kind,str(CACHE)];t=time.monotonic()
 with (OUT/(kind+'.log')).open('w') as f:
  try:code=subprocess.run(cmd,cwd=ROOT,env=env,stdout=f,stderr=subprocess.STDOUT,timeout=180).returncode
  except subprocess.TimeoutExpired:code='timeout'
 return {'kind':kind,'command':cmd,'exitCode':code,'elapsedSeconds':time.monotonic()-t,'passed':code==0}
with ThreadPoolExecutor(max_workers=5) as pool:results=list(pool.map(run,kinds))
for p in CACHE.iterdir():
 if p.is_file():(OUT/p.name).write_bytes(p.read_bytes())
after={str(p.relative_to(ROOT)):hashlib.sha256(p.read_bytes()).hexdigest() for p in paths};(OUT/'inputs-after.json').write_text(json.dumps(after,indent=2)+'\n')
summary={'workers':5,'blasThreadsPerProcess':1,'inputsUnchanged':before==after,'results':results,'passed':before==after and all(r['passed'] for r in results)};(OUT/'summary.json').write_text(json.dumps(summary,indent=2)+'\n');print(json.dumps(summary));sys.exit(0 if summary['passed'] else 1)
