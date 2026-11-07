from pathlib import Path
import datetime,fcntl,hashlib,json,os,subprocess,sys,tempfile
sys.dont_write_bytecode=True
H=Path(__file__).resolve().parent;ROOT=next(p for p in H.parents if (p/'Package.swift').exists())
sys.path.insert(0,str(H.parent.parent/'archived-pending-r21'));from bounded import run
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def save(n,j):(H/n).write_text(json.dumps(j,indent=2)+'\n')
assert not (H/'RESULT.json').exists()
pin=json.loads((H/'ENTRY.json').read_text());assert sha(Path(pin['sourceCheckpoint']))==pin['checkpointSHA256']
native=ROOT/pin['native'];cache=ROOT/'data/build-cache/swiftpm/tasks/native-layer-contact-r34-20261106'
old=json.loads((H.parent.parent/'occupied-layer-return-review-r32/ENTRY.json').read_text())
swift=subprocess.check_output(['xcrun','--find','swiftc'],text=True).strip();sdk=subprocess.check_output(['xcrun','--show-sdk-path'],text=True).strip();inc=ROOT/'Sources/OrientationEnvironment/include'
env={'PATH':'/usr/bin:/bin:/usr/sbin:/sbin','TMPDIR':os.environ.get('TMPDIR','/tmp'),'CONTACT_RESOURCES':old['resources'],'CONTACT_CHECKPOINT':pin['sourceCheckpoint'],'CONTACT_CORE_EXPECTED':str(native/'libBalloonCore.dylib')}
host=cache/'diagnose-stalled-r31-host'
argv=[swift,'-j','1','-O','-swift-version','5','-target','arm64-apple-macosx26.0','-sdk',sdk,'-I',str(native/'Modules'),'-I',str(inc),'-Xcc','-fmodule-map-file='+str(inc/'module.modulemap'),'-module-cache-path',str(cache/'module-cache'),'-L',str(native),'-lBalloonCore','-Xlinker','-rpath','-Xlinker',str(native),str(H/'main.swift'),'-o',str(host)]
if not host.exists():
    save('HOST-PLAN.json',{'argv':argv,'environment':env,'CoreBuilds':0,'mainSHA256':sha(H/'main.swift')})
    c=run(H/'execution','compile',argv,env,cwd=ROOT,seconds=120,limit=4*2**20);save('HOST-BUILD.json',{'compile':c,'hostSHA256':sha(host) if host.exists() else None});assert c['exitCode']==0
else:
    c=json.loads((H/'HOST-BUILD.json').read_text())['compile'];assert sha(host)==json.loads((H/'HOST-BUILD.json').read_text())['hostSHA256']
lock=Path('/tmp/balloon-core-build.lock').open('a+')
try:fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
except BlockingIOError:
    save('LOCK-PENDING.json',{'status':'PENDING_PEER_LOCK','atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),'WorldsStarted':0});lock.close();print('DIAGNOSTIC_PENDING_PEER_LOCK');sys.exit(0)
try:
    raw=Path(tempfile.mkdtemp(prefix='balloon-r34-stalled-r31-'));env['CONTACT_OUTPUT']=str(raw)
    save('RUN-PLAN.json',{'argv':[str(host)],'environment':env,'rawSystemTmp':str(raw),'newSubsteps':1,'newCoreBuilds':0,'AppLaunches':0,'valueCapture':'existing static opt-in + post-return Mirror of world value buffer, no callback'})
    e=run(H/'execution','run',[str(host)],env,cwd=ROOT,seconds=120,limit=32*2**20)
    rows=[json.loads(s) for s in (H/'execution/run.stdout').read_text().splitlines()]
    save('RESULT.json',{'compile':c,'run':e,'rows':rows,'rawRoot':str(raw),'CoreBuilds':0,'AppLaunches':0,'productionWrites':False})
    print(json.dumps({'exitCode':e['exitCode'],'result':[r for r in rows if r['kind'] in ['result','rejection']],'phaseRows':sum(len(r['rows']) for r in rows if r['kind']=='phase-capture')}));assert e['exitCode']==0
finally:
    fcntl.flock(lock,fcntl.LOCK_UN);lock.close()
    save('LOCK-RELEASED.json',{'status':'RELEASED','atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat()})
