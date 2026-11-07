"""Only after primary green: one normal World step + finite admission controls."""
from pathlib import Path
import fcntl,hashlib,json,os,subprocess,sys,tempfile,datetime
sys.dont_write_bytecode=True
H=Path(__file__).resolve().parent;ROOT=next(p for p in H.parents if (p/'Package.swift').exists())
sys.path.insert(0,str(H.parent.parent/'archived-pending-r21'));from bounded import run
def save(n,j):(H/n).write_text(json.dumps(j,indent=2)+'\n')
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
assert not (H/'CONTROLS-RESULT.json').exists()
primary=json.loads((H/'CANDIDATE-RESULT.json').read_text());assert primary['run']['exitCode']==0
end=next(x for x in primary['rows'] if x['kind']=='result')
assert end['status']=='MATERIAL_OVERLAP_CLEARED_AND_EIGHT_STEPS_HELD','do not run extra controls after a failed witness'
cache=ROOT/'data/build-cache/swiftpm/tasks/native-exact-endpoint-response-r43-20261106';native=cache/'candidate';inc=ROOT/'Sources/OrientationEnvironment/include'
swift=subprocess.check_output(['xcrun','--find','swiftc'],text=True).strip();sdk=subprocess.check_output(['xcrun','--show-sdk-path'],text=True).strip()
host=cache/'domain-controls';old=json.loads((H.parent.parent/'occupied-layer-return-review-r32/ENTRY.json').read_text())
env={'PATH':'/usr/bin:/bin:/usr/sbin:/sbin','TMPDIR':os.environ.get('TMPDIR','/tmp'),'CONTROL_RESOURCES':old['resources'],'CONTROL_CORE_EXPECTED':str(native/'libBalloonCore.dylib'),'CONTROL_CHECKPOINT':str(Path(primary['rawRoot'])/'terminal.checkpoint')}
argv=[swift,'-j','1','-O','-swift-version','5','-target','arm64-apple-macosx26.0','-sdk',sdk,'-I',str(native),'-I',str(inc),'-Xcc','-fmodule-map-file='+str(inc/'module.modulemap'),'-module-cache-path',str(cache/'module-cache'),'-L',str(native),'-lBalloonCore','-Xlinker','-rpath','-Xlinker',str(native),str(H/'controls.swift'),'-o',str(host)]
if not host.exists():
    save('CONTROLS-HOST-PLAN.json',{'argv':argv,'environment':env,'sourceSHA256':sha(H/'controls.swift'),'CoreBuilds':0,'AppBuilds':0})
    c=run(H/'control-execution','compile',argv,env,cwd=ROOT,seconds=120,limit=4*2**20);save('CONTROLS-HOST-BUILD.json',{'compile':c,'hostSHA256':sha(host) if host.exists() else None});assert c['exitCode']==0
else:
    c=json.loads((H/'CONTROLS-HOST-BUILD.json').read_text())['compile'];assert sha(host)==json.loads((H/'CONTROLS-HOST-BUILD.json').read_text())['hostSHA256']
lock=Path('/tmp/balloon-core-build.lock').open('a+')
try:fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
except BlockingIOError:
    save('CONTROLS-LOCK-PENDING.json',{'status':'PENDING_PEER_LOCK_NOT_RUN','atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),'controlsRun':0});lock.close();print('R43_CONTROLS_PENDING_PEER_LOCK');sys.exit(0)
try:
    raw=Path(tempfile.mkdtemp(prefix='balloon-r43-controls-'));env['CONTROL_OUTPUT']=str(raw)
    save('CONTROLS-RUN-PLAN.json',{'argv':[str(host)],'environment':env,'rawSystemTmp':str(raw),'actualNormalWorldPositiveFrames':1,'noOldScenarioReplays':True,'newCoreBuilds':0,'AppUI':0})
    e=run(H/'control-execution','run',[str(host)],env,cwd=ROOT,seconds=120,limit=16*2**20)
    rows=[json.loads(s) for s in (H/'control-execution/run.stdout').read_text().splitlines()]
    save('CONTROLS-RESULT.json',{'compile':c,'run':e,'rows':rows,'rawRoot':str(raw),'productionWrites':0,'AppUI':0})
    print(json.dumps({'exitCode':e['exitCode'],'checks':[r for r in rows if r['kind']=='check'],'result':[r for r in rows if r['kind'] in ['result','failure']]}));assert e['exitCode']==0,'control failure retained; no automatic retry'
finally:
    fcntl.flock(lock,fcntl.LOCK_UN);lock.close();save('CONTROLS-LOCK-RELEASED.json',{'status':'RELEASED','atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat()})
