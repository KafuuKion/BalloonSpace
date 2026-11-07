"""Compile tiny host; one lock-protected saved-state continuation, no replay."""
from pathlib import Path
import datetime,fcntl,hashlib,json,os,shutil,subprocess,sys,tempfile
sys.dont_write_bytecode=True
H=Path(__file__).resolve().parent;P=H.parent;ROOT=next(p for p in H.parents if (p/'Package.swift').exists())
sys.path.insert(0,str(H.parent.parent.parent/'archived-pending-r21'));from bounded import run
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def save(n,j):(H/n).write_text(json.dumps(j,indent=2)+'\n')
assert not (H/'CANDIDATE-RESULT.json').exists()
build=json.loads((P/'CANDIDATE-BUILD-RESULT.json').read_text());assert build['status']=='ISOLATED_COHERENT_CORE_PASS'
entry=json.loads((P/'HOST-ENTRY.json').read_text());source=Path(entry['checkpoint']);assert sha(source)==entry['checkpointSHA256']
cache=ROOT/'data/build-cache/swiftpm/tasks/native-coupled-escape-r39-20261106';native=cache/'candidate'
for name,row in build['artifacts'].items():
    p=Path(name);assert p.stat().st_size==row['bytes'] and sha(p)==row['sha256']
swift=subprocess.check_output(['xcrun','--find','swiftc'],text=True).strip();sdk=subprocess.check_output(['xcrun','--show-sdk-path'],text=True).strip()
inc=ROOT/'Sources/OrientationEnvironment/include';old=json.loads((H.parent.parent.parent/'occupied-layer-return-review-r32/ENTRY.json').read_text())
env={'PATH':'/usr/bin:/bin:/usr/sbin:/sbin','TMPDIR':os.environ.get('TMPDIR','/tmp'),'CONTACT_RESOURCES':old['resources'],'CONTACT_CHECKPOINT':str(source),'CONTACT_CORE_EXPECTED':str(native/'libBalloonCore.dylib')}
host=cache/'failure-causality-host'
argv=[swift,'-j','1','-O','-swift-version','5','-target','arm64-apple-macosx26.0','-sdk',sdk,'-I',str(native),'-I',str(inc),'-Xcc','-fmodule-map-file='+str(inc/'module.modulemap'),'-module-cache-path',str(cache/'module-cache'),'-L',str(native),'-lBalloonCore','-Xlinker','-rpath','-Xlinker',str(native),str(H/'main.swift'),'-o',str(host)]
save('CANDIDATE-HOST-PLAN.json',{'argv':argv,'environment':env,'sourceSHA256':sha(H/'main.swift'),'CoreBuilds':0,'AppBuilds':0,'Worlds':0})
if not host.exists():
    assert not (H/'candidate-execution/compile.process.json').exists()
    c=run(H/'candidate-execution','compile',argv,env,cwd=ROOT,seconds=120,limit=4*2**20)
    save('CANDIDATE-HOST-BUILD.json',{'compile':c,'hostSHA256':sha(host) if host.exists() else None})
    assert c['exitCode']==0
else:
    c=json.loads((H/'CANDIDATE-HOST-BUILD.json').read_text())['compile']
    assert sha(host)==json.loads((H/'CANDIDATE-HOST-BUILD.json').read_text())['hostSHA256']
lock=Path('/tmp/balloon-core-build.lock').open('a+')
try:fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
except BlockingIOError:
    save('CANDIDATE-WORLD-LOCK-PENDING.json',{'atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),'status':'PENDING_BUSY_NOT_STARTED','WorldExecutions':0,'action':'one candidate continuation from savedR32 state','target':str(host),'reason':'peer owns shared lock; no World/no tmp created/no retry','hostBuildComplete':True})
    lock.close();print('R39_WORLD_PENDING_PEER_LOCK',flush=True);sys.exit(0)
raw=None
try:
    assert shutil.disk_usage(ROOT).free>=14*2**30
    raw=Path(tempfile.mkdtemp(prefix='balloon-r39-failure-causality-'));env['CONTACT_OUTPUT']=str(raw)
    save('CANDIDATE-RUN-PLAN.json',{'argv':[str(host)],'environment':env,'sourceWorld':build['candidateWorldSHA256'],'oldApproachOrReleaseReplays':0,'newContinuationWorlds':1,'framesBound':1,'rawSystemTmp':str(raw)})
    e=run(H/'candidate-execution','run',[str(host)],env,cwd=ROOT,seconds=180,limit=32*2**20)
    rows=[json.loads(s) for s in (H/'candidate-execution/run.stdout').read_text().splitlines()]
    save('CANDIDATE-RESULT.json',{'compile':c,'run':e,'rows':rows,'rawRoot':str(raw),'hostSHA256':sha(host),'CoreBuilds':0,'AppBuilds':0,'AppLaunches':0,'productionModified':False})
    print(json.dumps({'exitCode':e['exitCode'],'result':[r for r in rows if r['kind'] in ['result','rejection']],'rawRoot':str(raw)}),flush=True)
    assert e['exitCode']==0,'actual candidate refusal/setup failure retained; no automatic retry'
finally:
    fcntl.flock(lock,fcntl.LOCK_UN);lock.close()
    save('CANDIDATE-WORLD-LOCK-RELEASED.json',{'atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),'status':'RELEASED','rawRoot':str(raw) if raw else None,'otherOwnerProcessesTouched':False})
