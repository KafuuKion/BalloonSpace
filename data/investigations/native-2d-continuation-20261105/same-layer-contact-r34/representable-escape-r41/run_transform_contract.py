"""One old/new pure transform contrast; zero physical advancement or UI."""
from pathlib import Path
import datetime, fcntl, hashlib, json, os, subprocess, sys
sys.dont_write_bytecode = True
H = Path(__file__).resolve().parent
ROOT = next(p for p in H.parents if (p / 'Package.swift').exists())
sys.path.insert(0, str(H.parent.parent / 'archived-pending-r21'))
from bounded import run
def save(name, value):
    (H / name).write_text(json.dumps(value, indent=2) + '\n')
def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()
assert not (H / 'TRANSFORM-CONTRACT-RESULT.json').exists()
checkpoint = H.parent / 'coherent-transport-gate-r37/raw/checkpoints/last-before.checkpoint'
assert sha(checkpoint) == '4bca41dd59553b23fb385e4a831b440d451236f51ecad975cd76762c54de6b78'
cache = ROOT / 'data/build-cache/swiftpm/tasks/native-representable-escape-r41-20261106'
old = ROOT / 'data/build-cache/swiftpm/tasks/native-coherent-transport-r37-20261106/candidate'
new = cache / 'candidate'
resources = json.loads((H.parent.parent / 'occupied-layer-return-review-r32/ENTRY.json').read_text())['resources']
swift = subprocess.check_output(['xcrun', '--find', 'swiftc'], text=True).strip()
sdk = subprocess.check_output(['xcrun', '--show-sdk-path'], text=True).strip()
inc = ROOT / 'Sources/OrientationEnvironment/include'
lock = Path('/tmp/balloon-core-build.lock').open('a+')
try:
    fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
except BlockingIOError:
    save('TRANSFORM-CONTRACT-PENDING.json', {'status': 'PENDING_BUSY_NO_CHILD_STARTED'})
    lock.close()
    sys.exit(0)
results = []
try:
    for label, native, expect in [('old', old, '0'), ('new', new, '1')]:
        host = cache / ('transform-contract-' + label)
        assert not host.exists()
        dylib = native / 'libBalloonCore.dylib'
        env = {'PATH': '/usr/bin:/bin:/usr/sbin:/sbin', 'TMPDIR': os.environ.get('TMPDIR', '/tmp'),
               'CONTRACT_RESOURCES': resources, 'CONTRACT_CHECKPOINT': str(checkpoint),
               'CONTRACT_EXPECT_PASS': expect, 'CONTRACT_CORE_EXPECTED': str(dylib)}
        argv = [swift, '-j', '1', '-O', '-swift-version', '5', '-target', 'arm64-apple-macosx26.0',
                '-sdk', sdk, '-I', str(native), '-I', str(inc), '-Xcc',
                '-fmodule-map-file=' + str(inc / 'module.modulemap'), '-module-cache-path',
                str(cache / 'module-cache'), '-L', str(native), '-lBalloonCore', '-Xlinker', '-rpath',
                '-Xlinker', str(native), str(H / 'transform_contract.swift'), '-o', str(host)]
        save('TRANSFORM-CONTRACT-' + label.upper() + '-PLAN.json', {
            'argv': argv, 'environment': env, 'checkpointSHA256': sha(checkpoint),
            'sourceSHA256': sha(H / 'transform_contract.swift'), 'librarySHA256': sha(dylib),
            'newCoreBuilds': 0, 'newPhysicalFrames': 0, 'AppUI': 0})
        output = H / 'transform-contract-execution' / label
        compiled = run(output, 'compile', argv, env, cwd=ROOT, seconds=120, limit=2**22)
        row = {'label': label, 'compile': compiled}
        results.append(row)
        save('TRANSFORM-CONTRACT-RESULT.json', {'status': 'IN_PROGRESS', 'results': results})
        assert compiled['exitCode'] == 0
        row['run'] = run(output, 'run', [str(host)], env, cwd=ROOT, seconds=60, limit=2**22)
        row['rows'] = [json.loads(s) for s in (output / 'run.stdout').read_text().splitlines()]
        save('TRANSFORM-CONTRACT-RESULT.json', {'status': 'IN_PROGRESS', 'results': results})
        assert row['run']['exitCode'] == 0, 'Actual contrast refusal retained; no retry'
    save('TRANSFORM-CONTRACT-RESULT.json', {'status': 'OLD_PROXY_REJECTS_NEW_ACTUAL_DOMAIN_PASSES',
         'results': results, 'newPhysicalFrames': 0, 'AppUI': 0,
         'scope': 'pure isolated transform gate only; R41 primary remains rejected, no adoption'})
    print(json.dumps({'status': 'OLD_PROXY_REJECTS_NEW_ACTUAL_DOMAIN_PASSES',
                      'results': [r['rows'] for r in results]}))
finally:
    fcntl.flock(lock, fcntl.LOCK_UN)
    lock.close()
    save('TRANSFORM-CONTRACT-LOCK-RELEASED.json', {'status': 'RELEASED',
         'atUTC': datetime.datetime.now(datetime.timezone.utc).isoformat()})
