#!/usr/bin/env python3
"""Prepared only. Explicit --execute is required for user-file writes or App launch."""
import argparse, hashlib, json, os, pathlib, plistlib, re, signal, socket, stat, subprocess, time, uuid

ENV_KEY = 'BALLOON_WORLD2_COHORT_ASSEMBLY'
CADENCE_ENV_KEY = 'BALLOON_FRAME_CADENCE_DIAGNOSTICS'
EXPECTED_APP_VERSION = '2.1.0'
EXPECTED_APP_BUILD = '4'
EXPECTED_ISLAND_CAP = 4
EXPECTED_BALLOON_COUNT = 4
EXPECTED_ORIGINAL_SIZE = {'world': 2240, 'settings': 9742}
EXPECTED_ORIGINAL_SHA256 = {
    'world': '796e90e78701daddad9533c704ed1eab981fb18ac7db3d8c2808f23451891f51',
    'settings': 'ec65f86735e7d3109b353912f52193c84ce5383216bc9b84854ccab20f32a3c1',
}
READ_COMMANDS = ('ping', 'metrics', 'list', 'retreat')
CLOCK = re.compile(r'世界：tick=(-?\d+)\s+simTime=([0-9]+(?:\.[0-9]+)?) s\s+暂停=(是|否)')

def digest(data): return hashlib.sha256(data).hexdigest()
def clock(report):
    m = CLOCK.search(report)
    if not m: raise RuntimeError('Unknown production retreat.report clock format')
    return {'tick': int(m[1]), 'simTime': float(m[2]), 'paused': m[3] == '是'}
def processes():
    result = subprocess.run(['/bin/ps', '-axo', 'pid=,comm='], capture_output=True, text=True, check=True, timeout=5)
    found = []
    for row in result.stdout.splitlines():
        fields = row.strip().split(None, 1)
        if len(fields) == 2 and pathlib.Path(fields[1]).name == 'BalloonSpace':
            found.append({'pid': int(fields[0]), 'executable': fields[1]})
    return found

def ensure_stopped():
    found = processes()
    if found: raise RuntimeError('BalloonSpace is running: ' + json.dumps(found))

def atomic_write(path, data, mode, displaced_dir):
    path.parent.mkdir(parents=True, exist_ok=True)
    temporary = path.with_name('.cadence-input-' + uuid.uuid4().hex)
    try:
        with temporary.open('xb') as out:
            out.write(data); out.flush(); os.fsync(out.fileno())
        os.chmod(temporary, mode)
        os.replace(temporary, path)
    finally:
        if temporary.exists(): temporary.rename(displaced_dir / temporary.name)

class Runner:
    def __init__(self, args):
        self.a = args; self.p = None; self.arm = None
        self.out = args.output.resolve(); self.out.mkdir(parents=True, exist_ok=False)
        self.log = (self.out/'events.ndjson').open('x', encoding='utf-8')
        self.original = {}; self.input = {}; self.identity = None
        self.mutated = False; self.began = time.monotonic(); self.deadline = self.began + args.total_seconds
        self.last_observed_frames = None; self.last_generation = None
        self.displaced = self.out/'displaced'; self.displaced.mkdir()
        self.stdout = None; self.stderr = None
        self.base_env = os.environ.copy()
    def emit(self, event, **fields):
        row = {'event': event, 'arm': self.arm, 'wallTime': time.time(), 'monotonic': time.monotonic(), **fields}
        self.log.write(json.dumps(row, ensure_ascii=False, allow_nan=False) + '\n')
        self.log.flush(); os.fsync(self.log.fileno())
    def remaining(self, deadline=None):
        end = min(self.deadline, deadline) if deadline is not None else self.deadline
        value = end - time.monotonic()
        if value <= 0: raise TimeoutError('Stage/overall active deadline reached')
        return value
    def request(self, command, args=None, deadline=None, cleanup=False):
        payload = {'command': command, 'args': args or {}}
        timeout = min(5, max(0.01, deadline - time.monotonic())) if cleanup else min(5, self.remaining(deadline))
        started = time.monotonic(); response = None
        self.emit('request', request=payload, startedMonotonic=started)
        try:
            with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as client:
                client.settimeout(timeout); client.connect(str(self.a.socket))
                client.sendall((json.dumps(payload)+'\n').encode()); data = bytearray()
                while b'\n' not in data:
                    # A request has a total deadline, not one fresh timeout for every recv.
                    end = started + timeout
                    client.settimeout(max(0.01, end-time.monotonic()))
                    part = client.recv(65536)
                    if not part: raise RuntimeError('IPC closed before response')
                    data.extend(part)
                    if len(data) > 4*1024*1024: raise RuntimeError('IPC response exceeds 4MiB')
                    if time.monotonic() >= end and b'\n' not in data: raise TimeoutError('IPC response deadline')
            response = json.loads(data.split(b'\n',1)[0])
            self.emit('response', request=payload, response=response, startedMonotonic=started,
                      completedMonotonic=time.monotonic())
            if response.get('ok') is not True: raise RuntimeError('IPC rejected: '+str(response))
            return response['result']
        except Exception as exc:
            self.emit('request.error', request=payload, error=repr(exc), response=response)
            raise
    def backup(self):
        ensure_stopped()
        for name,path in [('world', self.a.world), ('settings', self.a.settings)]:
            if path.is_symlink(): raise RuntimeError('Refuse symlink input: '+str(path))
            if path.exists():
                data = path.read_bytes(); info = path.stat()
                record = {'exists': True, 'path': str(path), 'sha256': digest(data),
                          'mode': stat.S_IMODE(info.st_mode), 'atimeNS': info.st_atime_ns, 'mtimeNS': info.st_mtime_ns}
                (self.out/(name+'.original.bytes')).write_bytes(data)
            else:
                data = None; record = {'exists': False, 'path': str(path), 'mode': 0o600}
            self.original[name] = (data,record)
            expected = EXPECTED_ORIGINAL_SHA256[name]
            if data is None or len(data) != EXPECTED_ORIGINAL_SIZE[name] or digest(data) != expected:
                raise RuntimeError('Refuse to replace '+name+' because original SHA256 does not match the audited guard')
            baseline = data
            json.loads(baseline)
            self.input[name] = baseline
            (self.out/(name+'.paired-input.bytes')).write_bytes(baseline)
        (self.out/'original-manifest.json').write_text(json.dumps({k:v[1] for k,v in self.original.items()},indent=2)+'\n')
        settings = json.loads(self.input['settings']); world = json.loads(self.input['world'])
        if settings.get('resetCountOnLaunch') is not False:
            raise RuntimeError('Paired restore requires resetCountOnLaunch=false in unchanged input settings')
        self.shapes = [b['shape'] for b in world['balloons']]
        if not self.shapes: raise RuntimeError('This startup performance experiment requires nonempty world input')
        if len(self.shapes) != EXPECTED_BALLOON_COUNT:
            raise RuntimeError('Fixture balloon count differs from expected count')
        self.emit('backup.complete', inputs={k:digest(v) for k,v in self.input.items()}, originals={k:v[1] for k,v in self.original.items()})
    def prepare_input(self):
        ensure_stopped()
        self.mutated = True # Finally must recover even if only the first replacement succeeds.
        for name,path in [('world',self.a.world),('settings',self.a.settings)]:
            atomic_write(path,self.input[name],self.original[name][1]['mode'],self.displaced)
            if digest(path.read_bytes()) != digest(self.input[name]): raise RuntimeError('Input byte mismatch')
        self.emit('arm.inputs.restored', sha256={k:digest(v) for k,v in self.input.items()})
    def verify_process(self):
        if self.p is None or self.p.poll() is not None: raise RuntimeError('Owned App exited')
        found = processes()
        if [item['pid'] for item in found] != [self.p.pid]: raise RuntimeError('Unexpected App process set: '+json.dumps(found))
        info=self.exe.stat()
        if (info.st_ino,info.st_size,info.st_mtime_ns)!=self.exe_stat: raise RuntimeError('App executable metadata changed during arm')
    def validate(self, data, assembly_enabled):
        ping,metrics,listing = (data[k] for k in ('ping','metrics','list'))
        if ping.get('build') != self.a.expected_revision: raise RuntimeError('Unexpected build revision')
        if ping.get('world2IslandParallelism') != EXPECTED_ISLAND_CAP: raise RuntimeError('Unexpected island worker cap')
        if ping.get('world2CohortAssemblyParallelism') is not assembly_enabled:
            raise RuntimeError('Ping cohort-assembly mode differs from requested arm')
        if ping.get('world2Authority') != 'published' or ping.get('world2Failure') is not None:
            raise RuntimeError('World2 is not successfully published')
        if listing.get('paused') is not False: raise RuntimeError('World paused')
        balloons = listing['balloons']
        if [b['shape'] for b in balloons] != self.shapes: raise RuntimeError('Startup object order/count differs from input')
        identity = [(b['id'],b['shape'],b['color']) for b in balloons]
        if self.identity is None: self.identity = identity
        if identity != self.identity: raise RuntimeError('Observed IDs/shapes/colors differ between identical-input arms')
        cadence = metrics.get('frameCadence')
        if not isinstance(cadence,dict) or cadence.get('enabled') is not True: raise RuntimeError('Diagnostic arm state mismatch')
        if cadence.get('environmentVariable') != CADENCE_ENV_KEY: raise RuntimeError('Unexpected diagnostic API')
        if data['clock']['paused']: raise RuntimeError('Report clock is paused')
        if metrics.get('world2CohortAssemblyParallelism') is not assembly_enabled:
            raise RuntimeError('Metrics cohort-assembly mode differs from requested arm')
        physics = cadence.get('physics')
        if not isinstance(physics, dict): raise RuntimeError('Enabled diagnostics lack physics snapshot')
        latest = physics.get('latestWork'); totals = physics.get('workTotals')
        if not isinstance(latest, dict): raise RuntimeError('Enabled diagnostics lack latestWork')
        if not isinstance(totals, dict): raise RuntimeError('Enabled diagnostics lack workTotals')
        generation = physics.get('generation')
        if not isinstance(generation, int): raise RuntimeError('Enabled diagnostics generation is missing')
        if self.last_generation is not None and generation != self.last_generation:
            raise RuntimeError('Enabled diagnostics generation changed during the run')
        self.last_generation = generation
        last_tick = physics.get('lastTick'); work_tick = latest.get('tick')
        if not isinstance(last_tick, int) or not isinstance(work_tick, int):
            raise RuntimeError('Enabled diagnostics tick/latestWork tick is missing')
        if last_tick != work_tick:
            raise RuntimeError('latestWork.tick differs from physics.lastTick in the same metrics snapshot')
        observed = totals.get('observedFrames')
        if not isinstance(observed, int) or observed < 0: raise RuntimeError('workTotals.observedFrames is missing or invalid')
        if self.last_observed_frames is not None and observed < self.last_observed_frames:
            raise RuntimeError('workTotals.observedFrames regressed during the measurement')
        self.last_observed_frames = observed
    def sample(self, deadline, assembly_enabled, phase):
        self.verify_process(); results = {}; started = time.monotonic()
        for command in READ_COMMANDS:
            results[command] = self.request(command, {'write':False} if command=='retreat' else {}, deadline=deadline)
        results['clock'] = clock(results['retreat']['report'])
        self.validate(results,assembly_enabled)
        physics = results['metrics']['frameCadence']['physics']
        latest = physics['latestWork']
        cohort_snapshot = {
            'requestedCohortAssembly': assembly_enabled,
            'pingCohortAssembly': results['ping'].get('world2CohortAssemblyParallelism'),
            'metricsCohortAssembly': results['metrics'].get('world2CohortAssemblyParallelism'),
            'powerLevel': results['metrics'].get('powerLevel'),
            'metricsFrame': {'latestWorkTick': latest.get('tick'), 'lastTick': physics.get('lastTick'),
                             'lastWorldTime': physics.get('lastWorldTime')},
            'retreatReportSimTime': results['clock']['simTime'],
            'ipcObservationsAreSequential': True,
            'activeWork': latest, 'workTotals': physics['workTotals'],
            'advancingPublications': physics['advancingPublications'],
            'normalSurfaces': [surface for surface in results['metrics']['frameCadence'].get('surfaces', [])
                               if surface.get('layer') == 'normal'],
        }
        self.emit('sample', phase=phase, data=results, cohortSnapshot=cohort_snapshot, ownedPID=self.p.pid,
                  sampleStartedMonotonic=started, sampleCompletedMonotonic=time.monotonic())
        return results
    def stop(self):
        if self.p is None: return
        limit = time.monotonic()+12
        if self.p.poll() is None:
            try:
                self.verify_process()
                self.request('quit',deadline=limit,cleanup=True)
            except Exception as exc: self.emit('quit.ipc.failed', error=repr(exc))
            try: self.p.wait(timeout=max(0.01,min(5,limit-time.monotonic())))
            except subprocess.TimeoutExpired:
                self.emit('quit.terminate.owned',pid=self.p.pid); self.p.terminate()
                try: self.p.wait(timeout=max(0.01,min(3,limit-time.monotonic())))
                except subprocess.TimeoutExpired:
                    self.emit('quit.kill.owned',pid=self.p.pid); self.p.kill(); self.p.wait(timeout=max(0.01,limit-time.monotonic()))
        self.emit('arm.exit',pid=self.p.pid,returncode=self.p.returncode)
        returncode = self.p.returncode
        self.p = None
        for file in (self.stdout,self.stderr):
            if file: file.close()
        self.stdout = self.stderr = None
        ensure_stopped()
        for name,path in [('world',self.a.world),('settings',self.a.settings)]:
            if path.exists():
                data=path.read_bytes(); (self.out/(self.arm+'.'+name+'.post-exit.bytes')).write_bytes(data)
                self.emit('arm.file.after',name=name,sha256=digest(data),differsFromInput=data!=self.input.get(name))
        if returncode != 0: raise RuntimeError('Owned App did not exit cleanly: '+str(returncode))
    def restore(self):
        if not self.mutated: return
        ensure_stopped()
        for name,path in [('world',self.a.world),('settings',self.a.settings)]:
            data,record=self.original[name]
            if data is not None:
                atomic_write(path,data,record['mode'],self.displaced)
                os.utime(path,ns=(record['atimeNS'],record['mtimeNS']))
                if path.read_bytes()!=data: raise RuntimeError('Original restore mismatch: '+name)
            elif path.exists():
                path.rename(self.displaced/(name+'.originally-absent.generated'))
            self.emit('original.restored',name=name,exists=record['exists'],sha256=digest(data) if data is not None else None)
    def run(self):
        error=None
        try:
            info=plistlib.loads((self.a.app_path/'Contents/Info.plist').read_bytes())
            executable=info['CFBundleExecutable']
            if '/' in executable or executable != 'BalloonSpace': raise RuntimeError('Unexpected bundle executable')
            self.exe=(self.a.app_path/'Contents/MacOS'/executable).resolve(); self.exe_hash=digest(self.exe.read_bytes())
            exe_info=self.exe.stat(); self.exe_stat=(exe_info.st_ino,exe_info.st_size,exe_info.st_mtime_ns)
            if info.get('CFBundleShortVersionString') != EXPECTED_APP_VERSION or str(info.get('CFBundleVersion')) != EXPECTED_APP_BUILD:
                raise RuntimeError('Unexpected bundle version/build')
            self.emit('experiment',appPath=str(self.a.app_path),executableSHA256=self.exe_hash,
                      revision=self.a.expected_revision,version=info.get('CFBundleShortVersionString'),build=info.get('CFBundleVersion'),
                      order='ABBA-cohort-assembly',arms=[0,1,1,0],sampleSeconds=self.a.sample_seconds,startupDeadlineSeconds=self.a.startup_seconds,
                      baselineEnvironmentPolicy='inherit same parent environment; only named overrides below are logged')
            self.backup()
            for index,assembly_enabled in enumerate([False,True,True,False],1):
                self.remaining(); self.arm=f'{index}-'+('enabled' if assembly_enabled else 'disabled')
                self.last_observed_frames = None; self.last_generation = None
                if digest(self.exe.read_bytes())!=self.exe_hash: raise RuntimeError('App executable SHA changed between arms')
                self.prepare_input()
                env=self.base_env.copy(); env[ENV_KEY]='1' if assembly_enabled else '0'
                env[CADENCE_ENV_KEY]='1'; env['VECLIB_MAXIMUM_THREADS']='1'
                self.stdout=(self.out/(self.arm+'.stdout.log')).open('xb'); self.stderr=(self.out/(self.arm+'.stderr.log')).open('xb')
                launched_wall=time.time(); self.p=subprocess.Popen([str(self.exe)],env=env,stdout=self.stdout,stderr=self.stderr)
                self.emit('arm.launch',pid=self.p.pid,environmentWhitelist={ENV_KEY:env.get(ENV_KEY),CADENCE_ENV_KEY:env.get(CADENCE_ENV_KEY),'VECLIB_MAXIMUM_THREADS':env.get('VECLIB_MAXIMUM_THREADS')})
                ready_end=min(self.deadline,time.monotonic()+self.a.startup_seconds); ready=None; previous=None
                while time.monotonic()<ready_end:
                    self.verify_process()
                    try:
                        if self.a.socket.stat().st_ctime < launched_wall-0.1: raise RuntimeError('Stale socket before owned launch')
                        data=self.sample(ready_end,assembly_enabled,'startup')
                        # Two published, same-object samples and actual sim advancement are required.
                        if previous and data['clock']['simTime']>previous['clock']['simTime']:
                            ready=data; break
                        previous=data
                    except (OSError,TimeoutError,RuntimeError) as exc:
                        self.emit('startup.wait',error=repr(exc)); previous=None
                    time.sleep(min(1,max(0,ready_end-time.monotonic())))
                if ready is None: raise RuntimeError('Startup did not reach two advancing published samples')
                self.emit('arm.ready',identity=self.identity,clock=ready['clock'])
                physics_before = ready['metrics']['frameCadence']['physics']
                observed_before = physics_before['workTotals']['observedFrames']
                end=min(self.deadline,time.monotonic()+self.a.sample_seconds); measurement_started=time.monotonic(); target=measurement_started
                last_sample = None
                while time.monotonic()<end:
                    last_sample = self.sample(end,assembly_enabled,'measurement'); target+=1
                    delay=min(target-time.monotonic(),end-time.monotonic())
                    if delay>0: time.sleep(delay)
                    else: self.emit('sample.schedule.late',seconds=-delay)
                physics_after = last_sample['metrics']['frameCadence']['physics'] if last_sample else None
                observed_after = physics_after['workTotals']['observedFrames'] if physics_after else None
                if observed_after is None or observed_after <= observed_before:
                    raise RuntimeError('workTotals.observedFrames did not advance during this arm')
                self.emit('arm.measurement.finished', elapsedSeconds=time.monotonic()-measurement_started,
                          observedFramesStart=observed_before, observedFramesEnd=observed_after,
                          latestWork=physics_after['latestWork'], workTotals=physics_after['workTotals'])
                self.stop()
        except BaseException as exc:
            error=exc; self.emit('experiment.error',error=repr(exc))
        finally:
            # Do not interrupt the bounded quit/original-byte restore halfway through.
            signal.signal(signal.SIGTERM, signal.SIG_IGN); signal.signal(signal.SIGINT, signal.SIG_IGN)
            cleanup_error=None
            for cleanup in (self.stop, self.restore):
                try: cleanup()
                except BaseException as exc:
                    cleanup_error=exc
                    self.emit('cleanup.error',operation=cleanup.__name__,error=repr(exc),manualRestoreManifest=str(self.out/'original-manifest.json'))
            for file in (self.stdout,self.stderr):
                if file and not file.closed: file.close()
            self.emit('experiment.finished',success=error is None and cleanup_error is None)
            self.log.close()
            if cleanup_error: raise cleanup_error
        if error: raise error

def main():
    base=pathlib.Path.home()/'Library/Application Support/BalloonSpace'
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--app-path',type=pathlib.Path,required=True);p.add_argument('--expected-revision',required=True)
    p.add_argument('--output',type=pathlib.Path,required=True)
    p.add_argument('--world',type=pathlib.Path,default=base/'world.json');p.add_argument('--settings',type=pathlib.Path,default=base/'settings.json')
    p.add_argument('--socket',type=pathlib.Path,default=base/'control.sock')
    p.add_argument('--sample-seconds',type=float,default=12);p.add_argument('--startup-seconds',type=float,default=20)
    p.add_argument('--total-seconds',type=float,default=180)
    p.add_argument('--execute',action='store_true')
    a=p.parse_args()
    if min(a.sample_seconds,a.startup_seconds,a.total_seconds)<=0: p.error('Deadlines must be positive')
    if not a.execute:
        print(json.dumps({'executed':False,'order':'ABBA-cohort-assembly','output':str(a.output),'appPath':str(a.app_path),
                          'plannedActiveLimitSeconds':a.total_seconds,'quitWaitLimitSeconds':12, 'fileRestoreIOBound':'local I/O and final process check, no claimed strict wall bound',
                          'arms':[0,1,1,0],'sampleSeconds':a.sample_seconds,'expectedRevision':a.expected_revision,'expectedVersion':EXPECTED_APP_VERSION,
                          'expectedBuild':EXPECTED_APP_BUILD,'expectedCap':EXPECTED_ISLAND_CAP,
                          'expectedBalloonCount':EXPECTED_BALLOON_COUNT,
                          'inputSizeGuards':EXPECTED_ORIGINAL_SIZE,'inputSHA256Guards':EXPECTED_ORIGINAL_SHA256,
                          'environmentOverrides':{ENV_KEY:['0','1'],CADENCE_ENV_KEY:'1','VECLIB_MAXIMUM_THREADS':'1'}},indent=2));return
    def interrupted(signum,frame): raise KeyboardInterrupt('signal '+str(signum))
    signal.signal(signal.SIGTERM,interrupted); signal.signal(signal.SIGINT,interrupted)
    data_root=pathlib.Path(__file__).resolve().parents[3]
    if not a.output.resolve().is_relative_to(data_root): p.error('Output must be inside project data/')
    if a.world.resolve()==a.settings.resolve(): p.error('World and settings paths must be distinct')
    ensure_stopped()
    Runner(a).run()
if __name__=='__main__': main()
