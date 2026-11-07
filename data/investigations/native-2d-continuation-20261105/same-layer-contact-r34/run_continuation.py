from pathlib import Path
import sys,json,os,hashlib,tempfile,subprocess,shutil
sys.dont_write_bytecode=True
H=Path(__file__).resolve().parent;ROOT=next(p for p in H.parents if (p/'Package.swift').exists());sys.path.insert(0,str(H.parent/'archived-pending-r21'));from bounded import run
entry=json.loads((H/'ENTRY.json').read_text());assert not (H/'RESULT.json').exists();assert shutil.disk_usage(ROOT).free>=14*2**30
cache=ROOT/'data/build-cache/swiftpm/tasks/native-layer-contact-r34-20261106';cache.mkdir(exist_ok=True);native=ROOT/'data/build-cache/swiftpm/tasks/native-explicit-grab-r31-20261106/current';raw=Path(tempfile.mkdtemp(prefix='balloon-same-layer-r34-'))
old=json.loads((H.parent/'occupied-layer-return-review-r32/ENTRY.json').read_text());swift=subprocess.check_output(['xcrun','--find','swiftc'],text=True).strip();sdk=subprocess.check_output(['xcrun','--show-sdk-path'],text=True).strip();env={'PATH':'/usr/bin:/bin:/usr/sbin:/sbin','TMPDIR':os.environ.get('TMPDIR','/tmp'),'CONTACT_OUTPUT':str(raw),'CONTACT_RESOURCES':old['resources'],'CONTACT_CHECKPOINT':entry['sourceCheckpoint'],'CONTACT_CORE_EXPECTED':str(native/'libBalloonCore.dylib')}
argv=[swift,'-j','1','-O','-swift-version','5','-target','arm64-apple-macosx26.0','-sdk',sdk,'-I',str(native/'Modules'),'-I',str(ROOT/'Sources/OrientationEnvironment/include'),'-Xcc','-fmodule-map-file='+str(ROOT/'Sources/OrientationEnvironment/include/module.modulemap'),'-module-cache-path',str(cache/'module-cache'),'-L',str(native),'-lBalloonCore','-Xlinker','-rpath','-Xlinker',str(native),str(H/'main.swift'),'-o',str(cache/'continuation-host')]
(H/'RUN-PLAN.json').write_text(json.dumps({'argv':argv,'environment':env,'newWorldExecutions':1,'oldScenarioReplays':0,'CoreBuilds':0,'AppLaunches':0,'rawSystemTmp':str(raw)},indent=2)+'\n')
c=run(H/'execution','compile',argv,env,cwd=ROOT,seconds=120,limit=4*2**20);assert c['exitCode']==0,'compile setup failure retained'
e=run(H/'execution','run',[str(cache/'continuation-host')],env,cwd=ROOT,seconds=180,limit=32*2**20)
rows=[json.loads(s) for s in (H/'execution/run.stdout').read_text().splitlines()]
(H/'RESULT.json').write_text(json.dumps({'compile':c,'run':e,'rows':rows,'rawRoot':str(raw),'hostSHA256':hashlib.sha256((cache/'continuation-host').read_bytes()).hexdigest(),'sourceSHA256':hashlib.sha256((H/'main.swift').read_bytes()).hexdigest(),'CoreBuilds':0,'AppBuilds':0,'AppLaunches':0,'productionModified':False},indent=2)+'\n')
print(json.dumps({'exitCode':e['exitCode'],'rows':len(rows),'result':[x for x in rows if x['kind'] in ['result','rejection']],'rawRoot':str(raw)}),flush=True)
assert e['exitCode']==0,'continuation failure retained, inspect once'
