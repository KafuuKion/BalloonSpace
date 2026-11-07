"""One isolated native Core. No product sources, App, UI or old scenario replay."""
from pathlib import Path
import datetime, fcntl, hashlib, json, os, shutil, subprocess, sys
sys.dont_write_bytecode=True
H=Path(__file__).resolve().parent
ROOT=next(p for p in H.parents if (p/'Package.swift').exists())
sys.path.insert(0,str(H.parent.parent/'archived-pending-r21'))
from bounded import run
def sha(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def save(name,j):(H/name).write_text(json.dumps(j,indent=2)+'\n')
assert not (H/'CANDIDATE-BUILD-RESULT.json').exists()
assert not (H/'CANDIDATE-BUILD-FAILURE.json').exists()
pin=json.loads((H/'CANDIDATE.json').read_text())
candidate=H/'candidate/PhysicsWorld.swift'
assert all(sha(H/'candidate'/name)==digest for name,digest in pin['postPins'].items())
prior=json.loads((H.parent.parent/'foreground-pointer-windows-r33/CORE-SOURCE-IDENTITY.json').read_text())['files']
sourcepins={}
for rel,row in prior.items():
    if rel=='packaging/liquid/build-profile.json':continue
    st=(ROOT/rel).stat()
    assert st.st_size==row['bytes'] and st.st_mtime_ns==row['mtimeNS'],rel
    sourcepins[rel]=row
assert len(sourcepins)==174
profile=ROOT/'packaging/liquid/build-profile.json'
profile_bytes=profile.read_bytes();p=json.loads(profile_bytes)
assert len(p['modules']['BalloonCore'])==45 and len(p['sources']['BalloonCore'])==171
assert sha(profile)=='a9d6f91324371c8122f8d4808bf99c9e34486e13a19c58b85042079196eb67be'
cache=ROOT/'data/build-cache/swiftpm/tasks/native-exact-endpoint-response-r43-20261106'
lock=Path('/tmp/balloon-core-build.lock').open('a+')
try:fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
except BlockingIOError:
    save('CANDIDATE-BUILD-LOCK-BLOCKED.json',{'atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),'result':'busy;no compiler started;other owner not touched'})
    lock.close();print('R43_BUILD_PENDING_PEER_LOCK',flush=True);sys.exit(0)
ledger=ROOT/'data/build-cache/swiftpm/task-variants.json';old=ledger.read_text();j=json.loads(old)
assert not any(x['name']==cache.name for x in j['variants'])
j['variants'].append({'name':cache.name,'status':'active','owner':'root sole product writer; accepted automatic transport R43','started_at':datetime.datetime.now(datetime.timezone.utc).isoformat(),'evidence':str(H.relative_to(ROOT)),'max_new_bytes':536870912,'storage_budget_note':'one coherent isolated3-source Core; one new saved-stall continuation, necessary domain controls only after green; no App/UI. ParentR31native protected.'})
assert ledger.read_text()==old;ledger.write_text(json.dumps(j,indent=2)+'\n')
assert not cache.exists();cache.mkdir();native=cache/'candidate';native.mkdir()
mc=cache/'module-cache';inc=ROOT/'Sources/OrientationEnvironment/include'
sdk=subprocess.check_output(['xcrun','--show-sdk-path'],text=True).strip()
swift=subprocess.check_output(['xcrun','--find','swiftc'],text=True).strip()
clang=subprocess.check_output(['xcrun','--find','clang'],text=True).strip()
sources=[H/'candidate'/n if n in pin['postPins'] else ROOT/'Sources/BalloonCore'/n for n in p['sources']['BalloonCore']]
commands=[
    [clang,'-c','-O2','-arch','arm64','-isysroot',sdk,'-mmacosx-version-min=26.0','-I',str(inc),str(ROOT/'Sources/OrientationEnvironment/OrientationEnvironment.c'),'-o',str(native/'OrientationEnvironment.o')],
    [swift,'-sdk',sdk,'-target','arm64-apple-macosx26.0','-swift-version','5','-O','-enable-testing',
     '-module-cache-path',str(mc),'-I',str(inc),'-Xcc','-fmodule-map-file='+str(inc/'module.modulemap'),
     *[v for d in p['modules']['BalloonCore'] for v in ['-D',d]],'-parse-as-library','-whole-module-optimization','-num-threads','1',
     '-emit-library','-emit-module','-module-name','BalloonCore','-emit-module-path',str(native/'BalloonCore.swiftmodule'),
     '-Xlinker','-install_name','-Xlinker','@rpath/libBalloonCore.dylib',*map(str,sources),str(native/'OrientationEnvironment.o'),'-o',str(native/'libBalloonCore.dylib')]
]
env={'PATH':'/usr/bin:/bin:/usr/sbin:/sbin','TMPDIR':os.environ.get('TMPDIR','/tmp'),'CLANG_MODULE_CACHE_PATH':str(mc)}
assert shutil.disk_usage(ROOT).free>=14*2**30
save('CANDIDATE-BUILD-PLAN.json',{'sourcePinsReused':sourcepins,'candidate':pin,'profileSHA256':sha(profile),'CoreDefines':p['modules']['BalloonCore'],'CoreSources':p['sources']['BalloonCore'],'commands':commands,'environment':env,'productWrites':False,'AppBuilds':0,'AppLaunches':0,'freeBeforeBytes':shutil.disk_usage(ROOT).free})
events=[]
try:
    for i,argv in enumerate(commands):
        print('R43_CANDIDATE_BUILD_STAGE_'+str(i),flush=True)
        ev=run(H/'candidate-build','compiler-'+str(i),argv,env,cwd=native,seconds=1200,limit=16*2**20)
        events.append(ev);assert ev['exitCode']==0
    assert profile.read_bytes()==profile_bytes and all(sha(H/'candidate'/name)==digest for name,digest in pin['postPins'].items())
    for rel,row in sourcepins.items():
        st=(ROOT/rel).stat();assert st.st_size==row['bytes'] and st.st_mtime_ns==row['mtimeNS'],rel
    save('CANDIDATE-BUILD-RESULT.json',{'status':'ISOLATED_COHERENT_CORE_PASS','events':events,'candidateWorldSHA256':pin['postPins']['PhysicsWorld.swift'],'candidatePostPins':pin['postPins'],'artifacts':{str(q):{'sha256':sha(q),'bytes':q.stat().st_size} for q in native.iterdir() if q.is_file()},'productionSourcesUnchanged':True,'AppBuilds':0,'AppLaunches':0,'WorldExecutions':0,'freeAfterBytes':shutil.disk_usage(ROOT).free})
    print('R43_CANDIDATE_CORE_PASS',flush=True)
except BaseException as error:
    save('CANDIDATE-BUILD-FAILURE.json',{'error':repr(error),'events':events,'automaticRetry':False,'productWrites':False})
    raise
finally:
    fcntl.flock(lock,fcntl.LOCK_UN);lock.close()
