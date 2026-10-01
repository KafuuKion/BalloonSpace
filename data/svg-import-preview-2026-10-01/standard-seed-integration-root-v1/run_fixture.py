from pathlib import Path
import hashlib,json,os,subprocess,sys,time,shutil
ROOT=Path(__file__).resolve().parents[3];HERE=Path(__file__).resolve().parent;OUT=HERE/'execution-v7';OUT.mkdir(exist_ok=False)
CACHE=ROOT/'.build/standard-seed-integration-fixture-v7';CACHE.mkdir(exist_ok=False)
SOURCE=HERE/'root-reviewed-v4/main.swift'
OBJECT_ROOT=ROOT/'.build/arm64-apple-macosx/release'
objects=sorted(p for module in ['BalloonCore','BalloonMeshKit'] for p in (OBJECT_ROOT/(module+'.build')).glob('*.o') if p.name!='main.swift.o')
assert objects and not any('Tests' in str(p) or p.name=='main.swift.o' for p in objects)
links=CACHE/'objects.txt';links.write_text(''.join(str(p)+'\n' for p in objects))
exe=CACHE/'seed-fixture';env=os.environ.copy();env.update(SWIFTPM_MODULECACHE_OVERRIDE=str(ROOT/'.build/module-cache'),CLANG_MODULE_CACHE_PATH=str(ROOT/'.build/module-cache'))
sources=[ROOT/'Sources/BalloonSpace'/name for name in ['CustomShapeModel.swift','CustomShapeStore.swift','PatternImageLibrary.swift','CustomShapeImportPreviewModel.swift','CustomShapeGeometryInput.swift','CustomShapeNeckCutGeometry.swift','FrozenRoundStandardNeckProfile.swift','CustomShapeStandardNeckBoundary.swift','CustomShapeStandardMeshBuilder.swift','CustomShapeAutomaticRegionPreparation.swift','CustomShapeStandardMeshSeedExporter.swift']]
commands=[('compile',['swiftc','-O','-I',str(OBJECT_ROOT/'Modules'),'-module-cache-path',str(ROOT/'.build/module-cache'),*map(str,sources),str(SOURCE),'@'+str(links),'-o',str(exe)]),('emit',[str(exe),'--emit-seeds',str(CACHE/'seeds')])]
record={'productionSources':[{'path':str(p.relative_to(ROOT)),'sha256':hashlib.sha256(p.read_bytes()).hexdigest()} for p in sources],'objects':[{'path':str(p.relative_to(ROOT)),'sha256':hashlib.sha256(p.read_bytes()).hexdigest()} for p in objects],'sourceSHA256':hashlib.sha256(SOURCE.read_bytes()).hexdigest(),'appStarted':False,'integrationTimeSteps':False,'stages':[]}
for name,cmd in commands:
 t=time.monotonic()
 with (OUT/(name+'.log')).open('w') as f:
  try:code=subprocess.run(cmd,cwd=ROOT,env=env,stdout=f,stderr=subprocess.STDOUT,timeout=180).returncode
  except subprocess.TimeoutExpired:code='timeout'
 record['stages'].append({'stage':name,'command':cmd,'exitCode':code,'elapsedSeconds':time.monotonic()-t});(OUT/'execution.json').write_text(json.dumps(record,indent=2)+'\n')
 print(name+': '+str(code),flush=True)
 if code!=0:raise SystemExit(1)
shutil.copytree(CACHE/'seeds',OUT/'seeds')
files={str(p.relative_to(OUT)):hashlib.sha256(p.read_bytes()).hexdigest() for p in (OUT/'seeds').rglob('*') if p.is_file()};(OUT/'artifact-sha256.json').write_text(json.dumps(files,indent=2)+'\n')
print('Actual seed bytes archived; no GUI or physics time step.',flush=True)
