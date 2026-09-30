#!/usr/bin/env python3
"""One enabled-arm, PID-scoped macOS sample capture. Preparation only; requires --execute."""
import argparse, hashlib, json, os, pathlib, plistlib, signal, socket, stat, subprocess, time, uuid

APP_NAME = 'BalloonSpace'
DIAGNOSTIC_ENV = 'BALLOON_FRAME_CADENCE_DIAGNOSTICS'
READ_COMMANDS = ('ping', 'metrics', 'list', 'retreat')
ROOT = pathlib.Path(__file__).resolve().parents[4]
BASE_RUNNER = ROOT / 'data/investigations/presentation-cadence-2026-10-01/native-paired/run_pair-frozen-v2-103b8ae1.py'

def sha(data): return hashlib.sha256(data).hexdigest()
def now_utc():
    return time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime())
def process_rows():
    r = subprocess.run(['/bin/ps', '-axo', 'pid=,comm='], check=True, capture_output=True, text=True, timeout=3)
    found=[]
    for line in r.stdout.splitlines():
        fields=line.strip().split(None,1)
        if len(fields)==2 and pathlib.Path(fields[1]).name==APP_NAME:
            found.append({'pid':int(fields[0]),'comm':fields[1]})
    return found
def ensure_no_app():
    found=process_rows()
    if found: raise RuntimeError('Refusing to launch or restore while BalloonSpace process exists: '+json.dumps(found))
def atomic_replace(path, data, mode, displaced):
    path.parent.mkdir(parents=True,exist_ok=True)
    temp=path.with_name('.native-profile-'+uuid.uuid4().hex)
    try:
        with temp.open('xb') as f:
            f.write(data); f.flush(); os.fsync(f.fileno())
        os.chmod(temp,mode); os.replace(temp,path)
    finally:
        if temp.exists(): temp.rename(displaced/temp.name)

class Run:
    def __init__(self,a):
        self.a=a; self.out=a.output.resolve(); self.out.mkdir(parents=True,exist_ok=False)
        self.log=(self.out/'events.ndjson').open('x',encoding='utf-8')
        self.p=None; self.stdout=None; self.stderr=None; self.mutated=False
        self.started=time.monotonic(); self.deadline=self.started+48.0
        self.original={}; self.world_bytes=None; self.settings_bytes=None; self.identity=None
        self.displaced=self.out/'displaced'; self.displaced.mkdir()
    def emit(self,event,**kw):
        row={'event':event,'utc':now_utc(),'wallTime':time.time(),'monotonic':time.monotonic(),**kw}
        self.log.write(json.dumps(row,ensure_ascii=False,allow_nan=False)+'\n'); self.log.flush(); os.fsync(self.log.fileno())
    def remaining(self):
        n=self.deadline-time.monotonic()
        if n<=0: raise TimeoutError('48-second active collection deadline reached')
        return n
    def request(self,cmd,args=None,cleanup=False):
        payload={'command':cmd,'args':args or {}}
        timeout=2.0 if cleanup else min(2.0,self.remaining())
        start=time.monotonic()
        with socket.socket(socket.AF_UNIX,socket.SOCK_STREAM) as s:
            s.settimeout(timeout); s.connect(str(self.a.socket)); s.sendall((json.dumps(payload)+'\n').encode())
            buf=bytearray(); end=start+timeout
            while b'\n' not in buf:
                s.settimeout(max(.01,end-time.monotonic())); part=s.recv(65536)
                if not part: raise RuntimeError('IPC closed without response')
                buf.extend(part)
                if len(buf)>4*1024*1024: raise RuntimeError('IPC response too large')
            response=json.loads(buf.split(b'\n',1)[0])
        self.emit('ipc',request=payload,response=response,elapsed=time.monotonic()-start)
        if response.get('ok') is not True: raise RuntimeError('IPC failed: '+str(response))
        return response['result']
    def snapshot(self,phase):
        self.verify_owned()
        data={name:self.request(name,{'write':False} if name=='retreat' else {}) for name in READ_COMMANDS}
        ping,metrics,listing=data['ping'],data['metrics'],data['list']
        if ping.get('build')!=self.a.revision: raise RuntimeError('Unexpected build revision')
        if ping.get('world2IslandParallelism')!=4 or ping.get('world2Authority')!='published' or ping.get('world2Failure') is not None:
            raise RuntimeError('Published cap4 world authority/failure gate did not pass')
        if ping.get('world2CohortAssemblyParallelism') is not True or metrics.get('world2CohortAssemblyParallelism') is not True:
            raise RuntimeError('Expected actual cohort assembly enabled in ping and metrics')
        balloons=listing.get('balloons',[])
        if listing.get('paused') is not False or len(balloons)!=4: raise RuntimeError('Expected four unpaused balloons')
        if [b.get('shape') for b in balloons]!=self.expected_shapes: raise RuntimeError('Balloon shapes/order differ from the original world')
        ident=[(b.get('id'),b.get('shape'),b.get('color')) for b in balloons]
        if self.identity is None: self.identity=ident
        if ident!=self.identity: raise RuntimeError('Balloon identity/order changed during single arm')
        cadence=metrics.get('frameCadence')
        if not isinstance(cadence,dict) or cadence.get('enabled') is not True or cadence.get('environmentVariable')!=DIAGNOSTIC_ENV:
            raise RuntimeError('Expected enabled frame cadence diagnostics')
        self.emit('snapshot',phase=phase,pid=self.p.pid,balloons=ident,data=data)
        return data
    def verify_owned(self):
        if self.p is None or self.p.poll() is not None: raise RuntimeError('Owned App process exited')
        rows=process_rows()
        if [r['pid'] for r in rows]!=[self.p.pid]: raise RuntimeError('App process set changed: '+json.dumps(rows))
        if self.exe.resolve()!=pathlib.Path(self.p.args[0]).resolve(): raise RuntimeError('Owned executable path mismatch')
        st=self.exe.stat()
        if (st.st_ino,st.st_size,st.st_mtime_ns)!=self.exe_stat: raise RuntimeError('App executable metadata changed')
    def backup(self):
        ensure_no_app()
        for key,path in [('world',self.a.world),('settings',self.a.settings)]:
            if path.is_symlink(): raise RuntimeError('Refuse symlink: '+str(path))
            if not path.exists(): raise RuntimeError('Required original file missing: '+str(path))
            data=path.read_bytes(); st=path.stat()
            self.original[key]={'path':str(path),'sha256':sha(data),'mode':stat.S_IMODE(st.st_mode),'atimeNS':st.st_atime_ns,'mtimeNS':st.st_mtime_ns,'bytes':data}
            (self.out/(key+'.original.bytes')).write_bytes(data)
        expected={'world':'796e90e78701daddad9533c704ed1eab981fb18ac7db3d8c2808f23451891f51','settings':'ec65f86735e7d3109b353912f52193c84ce5383216bc9b84854ccab20f32a3c1'}
        for key,rec in self.original.items():
            if rec['sha256'] != expected[key]: raise RuntimeError('Input original SHA guard mismatch: '+key)
        self.world_bytes=self.original['world']['bytes']; self.settings_bytes=self.original['settings']['bytes']
        settings=json.loads(self.settings_bytes); world=json.loads(self.world_bytes)
        self.expected_shapes=[b.get('shape') for b in world.get('balloons',[])]
        if settings.get('resetCountOnLaunch') is not False: raise RuntimeError('Original settings must already have resetCountOnLaunch=false')
        if len(world.get('balloons',[]))!=4: raise RuntimeError('Original world must contain exactly four balloons')
        manifest={k:{x:y for x,y in v.items() if x!='bytes'} for k,v in self.original.items()}
        (self.out/'original-manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
        self.emit('backup.complete',inputs={k:v['sha256'] for k,v in self.original.items()})
    def restore_inputs(self):
        if not self.mutated: return
        ensure_no_app()
        for key,path in [('world',self.a.world),('settings',self.a.settings)]:
            rec=self.original[key]; data=rec['bytes']
            atomic_replace(path,data,rec['mode'],self.displaced); os.utime(path,ns=(rec['atimeNS'],rec['mtimeNS']))
            if path.read_bytes()!=data: raise RuntimeError('Restore byte check failed: '+key)
            self.emit('input.restored',key=key,sha256=sha(data))
    def stop(self):
        if self.p is None: return
        p=self.p; stop_end=time.monotonic()+7.0
        if p.poll() is None:
            try:
                self.verify_owned(); self.request('quit',cleanup=True)
            except Exception as e: self.emit('quit.ipc.error',error=repr(e))
            try: p.wait(timeout=max(.05,min(3.0,stop_end-time.monotonic())))
            except subprocess.TimeoutExpired:
                self.emit('quit.terminate.owned',pid=p.pid); p.terminate()
                try: p.wait(timeout=max(.05,min(2.0,stop_end-time.monotonic())))
                except subprocess.TimeoutExpired:
                    self.emit('quit.kill.owned',pid=p.pid); p.kill(); p.wait(timeout=max(.05,stop_end-time.monotonic()))
        code=p.returncode; self.emit('app.exit',pid=p.pid,returncode=code); self.p=None
        for f in (self.stdout,self.stderr):
            if f: f.close()
        self.stdout=self.stderr=None
        ensure_no_app()
        for key,path in [('world',self.a.world),('settings',self.a.settings)]:
            if path.exists():
                data=path.read_bytes(); (self.out/(key+'.post-exit.bytes')).write_bytes(data)
                self.emit('post-exit.file',key=key,sha256=sha(data),differsFromOriginal=data!=self.original[key]['bytes'])
        if code!=0: raise RuntimeError('App exit status '+str(code))
    def run(self):
        failure=None; cleanup_failure=None
        try:
            info=plistlib.loads((self.a.app/'Contents/Info.plist').read_bytes())
            if info.get('CFBundleExecutable')!=APP_NAME or info.get('CFBundleShortVersionString')!='2.1.0' or str(info.get('CFBundleVersion'))!='4':
                raise RuntimeError('Unexpected bundle identity/version/build')
            self.exe=(self.a.app/'Contents/MacOS'/APP_NAME).resolve(); exe_sha=sha(self.exe.read_bytes())
            st=self.exe.stat(); exe_stat=(st.st_ino,st.st_size,st.st_mtime_ns); self.exe_stat=exe_stat
            base_sha=sha(BASE_RUNNER.read_bytes())
            if base_sha!='103b8ae1f3ddc7fbbb9cd80f033c63b7a0b4a14f1c1e959f5bc7c455230f423c': raise RuntimeError('Frozen baseline runner drifted')
            self.emit('stage',appPath=str(self.a.app),bundleIdentifier=info.get('CFBundleIdentifier'),executable=str(self.exe),
                      runnerSHA256=sha(pathlib.Path(__file__).read_bytes()),
                      executableSHA256=exe_sha,version=info.get('CFBundleShortVersionString'),build=info.get('CFBundleVersion'),
                      expectedRevision=self.a.revision,expectedIslandCap=4,expectedBalloons=4,
                      baselineRunner=str(BASE_RUNNER),baselineRunnerSHA256=base_sha,
                      profiler='/usr/bin/sample',profilerDurationSeconds=3,postProfileSamples=3,
                      activeCollectionLimitSeconds=48,cleanupWaitLimitSeconds=7)
            self.backup(); ensure_no_app()
            self.mutated=True
            # Restore exactly the captured bytes before the sole startup; no settings/world mutation is introduced.
            for key,path in [('world',self.a.world),('settings',self.a.settings)]:
                rec=self.original[key]; atomic_replace(path,rec['bytes'],rec['mode'],self.displaced)
                if path.read_bytes()!=rec['bytes']: raise RuntimeError('Startup input byte mismatch: '+key)
            self.emit('inputs.ready',worldSHA256=self.original['world']['sha256'],settingsSHA256=self.original['settings']['sha256'])
            env=os.environ.copy(); env[DIAGNOSTIC_ENV]='1'; env['BALLOON_WORLD2_COHORT_ASSEMBLY']='1'; env['VECLIB_MAXIMUM_THREADS']='1'
            self.stdout=(self.out/'app.stdout.log').open('xb'); self.stderr=(self.out/'app.stderr.log').open('xb')
            launch_wall=time.time(); self.p=subprocess.Popen([str(self.exe)],env=env,stdout=self.stdout,stderr=self.stderr)
            self.emit('app.launch',pid=self.p.pid,environmentWhitelist={DIAGNOSTIC_ENV:env.get(DIAGNOSTIC_ENV),'VECLIB_MAXIMUM_THREADS':env.get('VECLIB_MAXIMUM_THREADS'),'BALLOON_WORLD2_COHORT_ASSEMBLY':env.get('BALLOON_WORLD2_COHORT_ASSEMBLY')})
            ready_deadline=min(self.deadline,time.monotonic()+20); previous=None; ready=False
            while time.monotonic()<ready_deadline:
                if self.exe.stat().st_ino!=exe_stat[0] or self.exe.stat().st_size!=exe_stat[1] or self.exe.stat().st_mtime_ns!=exe_stat[2]:
                    raise RuntimeError('App executable metadata changed')
                try:
                    if self.a.socket.stat().st_ctime < launch_wall-.1: raise RuntimeError('Stale control socket')
                    current=self.snapshot('readiness')
                    clock=current['retreat']['report']
                    import re
                    m=re.search(r'世界：tick=(-?\d+)\s+simTime=([0-9]+(?:\.[0-9]+)?) s\s+暂停=(是|否)',clock)
                    if not m: raise RuntimeError('Unknown retreat clock report')
                    stamp=(int(m[1]),float(m[2]))
                    if previous and stamp[0]>previous[0] and stamp[1]>previous[1]: ready=True; break
                    previous=stamp
                except (OSError,TimeoutError,RuntimeError) as e:
                    self.emit('readiness.wait',error=repr(e)); previous=None
                time.sleep(min(1,max(0,ready_deadline-time.monotonic())))
            if not ready: raise RuntimeError('Did not observe two advancing published startup snapshots')
            self.emit('startup.ready',pid=self.p.pid,identity=self.identity)
            raw=self.out/'raw.txt'
            self.verify_owned(); profile_start=now_utc(); self.emit('sample.start',pid=self.p.pid,utcStart=profile_start,seconds=3)
            result=subprocess.run(['/usr/bin/sample',str(self.p.pid),'3','-file',str(raw)],capture_output=True,text=True,timeout=min(8,self.remaining()))
            self.emit('sample.finish',pid=self.p.pid,utcEnd=now_utc(),exitCode=result.returncode,rawExists=raw.is_file(),rawBytes=raw.stat().st_size if raw.exists() else None,stdout=result.stdout,stderr=result.stderr)
            if result.returncode!=0 or not raw.is_file() or raw.stat().st_size==0: raise RuntimeError('sample command failed or raw.txt missing/empty')
            for i in range(1,4):
                target=time.monotonic()+1
                self.snapshot('post-profile-'+str(i))
                delay=target-time.monotonic()
                if delay>0: time.sleep(min(delay,self.remaining()))
            self.emit('collection.complete',success=True)
        except BaseException as e:
            failure=e; self.emit('collection.error',error=repr(e))
        finally:
            signal.signal(signal.SIGTERM,signal.SIG_IGN); signal.signal(signal.SIGINT,signal.SIG_IGN)
            for fn in (self.stop,self.restore_inputs):
                try: fn()
                except BaseException as e:
                    cleanup_failure=e; self.emit('cleanup.error',operation=fn.__name__,error=repr(e),manifest=str(self.out/'original-manifest.json'))
            for f in (self.stdout,self.stderr):
                if f and not f.closed: f.close()
            self.emit('finished',success=failure is None and cleanup_failure is None)
            self.log.close()
        if cleanup_failure: raise cleanup_failure
        if failure: raise failure

def main():
    base=pathlib.Path.home()/'Library/Application Support/BalloonSpace'
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--app',type=pathlib.Path,required=True)
    p.add_argument('--revision',default='8730537')
    p.add_argument('--output',type=pathlib.Path,required=True)
    p.add_argument('--world',type=pathlib.Path,default=base/'world.json')
    p.add_argument('--settings',type=pathlib.Path,default=base/'settings.json')
    p.add_argument('--socket',type=pathlib.Path,default=base/'control.sock')
    p.add_argument('--execute',action='store_true')
    a=p.parse_args()
    if not a.execute:
        print(json.dumps({'executed':False,'app':str(a.app),'expectedRevision':a.revision,'version':'2.1.0','build':'4','cap':4,'balloonCount':4,'profileSeconds':3,'postProfileSamples':3,'activeCollectionDeadlineSeconds':48,'cleanupWaitLimitSeconds':7},indent=2)); return
    if not a.output.resolve().is_relative_to(ROOT/'data'): p.error('Output must be within repository data/')
    if a.world.resolve()==a.settings.resolve(): p.error('World and settings paths must differ')
    def interrupted(signum,frame): raise KeyboardInterrupt('signal '+str(signum))
    signal.signal(signal.SIGTERM,interrupted); signal.signal(signal.SIGINT,interrupted)
    Run(a).run()
if __name__=='__main__': main()
