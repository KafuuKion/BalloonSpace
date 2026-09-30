"""Root-reviewed, serial build/numerical/exclusive benchmark stages; production files stay untouched."""
from datetime import datetime, timezone
import hashlib, json, os, signal, subprocess, time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[2]
PKG = HERE / 'package'
OUT = HERE / 'isolated-review-executed'

def sha(p): return hashlib.sha256(p.read_bytes()).hexdigest()
def utc(): return datetime.now(timezone.utc).isoformat()
def inputs():
    paths = [PKG / 'Package.swift']
    for category in ['Sources', 'Tests', 'Resources']:
        paths += [p for p in (PKG / category).rglob('*') if p.is_file()]
    paths += [ROOT / 'Sources/BalloonWorld2/Kernel.swift', ROOT / 'Sources/BalloonWorld2/World.swift']
    return {str(p.relative_to(ROOT)): sha(p) for p in sorted(paths)}

def main():
    OUT.mkdir(exist_ok=False)
    frozen = inputs()
    meta = dict(started_at_utc=utc(), runner_sha256=sha(Path(__file__)), inputs=frozen, production_applied=False, stages=[])
    manifest = OUT / 'run-summary.json'
    def save(): manifest.write_text(json.dumps(meta, indent=2)+'\n')
    save()
    env = os.environ.copy()
    for name in ['BALLOON_FRAME_CADENCE_DIAGNOSTICS', 'BALLOON_SPARSE_BUFFER_NIL_BENCH', 'BALLOON_SPARSE_BUFFER_TRAJECTORY']:
        env.pop(name, None)
    env['VECLIB_MAXIMUM_THREADS'] = '1'
    package = ['--package-path', str(PKG), '-c', 'release', '--disable-sandbox']
    stages = [
        ('build-four-jobs', ['swift','build',*package,'--build-tests','--jobs','4','-Xswiftc','-enable-testing'], {}, 300),
        ('numerical-nine-workers', ['swift','test',*package,'--skip-build','--parallel','--num-workers','9','--filter','SparseBaseValueBufferTests|SparseBufferWorldActivationTests|BufferedLocalCurvatureSparseSolveTests|BufferedAcceleratedSchurSolveTests'], {}, 180),
        ('independent-and-collision32-exclusive', ['swift','test',*package,'--skip-build','--filter','SparseBufferNilObserverBenchmarkTests'], {'BALLOON_SPARSE_BUFFER_NIL_BENCH':'1'}, 120),
        ('collision600-exclusive', ['swift','test',*package,'--skip-build','--filter','SparseBufferNilObserverBenchmarkTests/testFourRealMeshCollisionChainNilObserversWhenRequested'], {'BALLOON_SPARSE_BUFFER_NIL_BENCH':'1','BALLOON_SPARSE_BUFFER_TRAJECTORY':'1'}, 120),
    ]
    for name, argv, overrides, limit in stages:
        if inputs() != frozen: raise RuntimeError('Frozen input drift before '+name)
        row = dict(name=name, argv=argv, environment_overrides={'VECLIB_MAXIMUM_THREADS':'1',**overrides}, started_at_utc=utc(), timeout_s=limit)
        meta['stages'].append(row); save()
        print('Starting '+name, flush=True)
        started = time.monotonic()
        with (OUT/(name+'.stdout.log')).open('wb') as out, (OUT/(name+'.stderr.log')).open('wb') as err:
            proc = subprocess.Popen(argv, cwd=ROOT, env={**env,**overrides}, stdout=out, stderr=err, start_new_session=True)
            try:
                code = proc.wait(timeout=limit)
            except BaseException as exc:
                row['interruption'] = repr(exc)
                try: os.killpg(proc.pid, signal.SIGTERM)
                except ProcessLookupError: pass
                try: proc.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    os.killpg(proc.pid, signal.SIGKILL); proc.wait()
                row.update(exit_code=proc.returncode, wall_s=time.monotonic()-started, finished_at_utc=utc()); save()
                raise
        row.update(exit_code=code, wall_s=time.monotonic()-started, finished_at_utc=utc(), input_drift=inputs()!=frozen)
        save(); print('Finished '+name+': exit='+str(code)+', wall='+str(row['wall_s']), flush=True)
        if code or row['input_drift']: return 1
    meta.update(finished_at_utc=utc(), input_drift=inputs()!=frozen, passed=all(r['exit_code']==0 and not r['input_drift'] for r in meta['stages']))
    save()
    return int(not meta['passed'])

if __name__ == '__main__': raise SystemExit(main())
