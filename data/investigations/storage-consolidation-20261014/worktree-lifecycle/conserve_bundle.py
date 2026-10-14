#!/usr/bin/env python3
"""Create traceable conservation refs and one capped self-contained worktree bundle."""
import datetime
import hashlib
import json
import os
from pathlib import Path
import subprocess
import time

ROOT = Path('~/Documents/Dev/BalloonSpace')
OUT = ROOT / 'data/investigations/storage-consolidation-20261014/worktree-lifecycle'
ARCHIVE = ROOT / 'data/archives/worktree-conservation-20261014'
PREFIX = 'refs/conservation/worktree-lifecycle-20261014/'
ENV = dict(os.environ, GIT_OPTIONAL_LOCKS='0', GIT_NO_REPLACE_OBJECTS='1', GIT_NO_LAZY_FETCH='1')
for k in ['GIT_DIR', 'GIT_COMMON_DIR', 'GIT_OBJECT_DIRECTORY', 'GIT_ALTERNATE_OBJECT_DIRECTORIES', 'GIT_INDEX_FILE', 'GIT_WORK_TREE']:
    ENV.pop(k, None)
GIT = ['/usr/bin/git', '-c', 'core.hooksPath=/dev/null', '-c', 'gc.auto=0', '-c', 'maintenance.auto=false',
       '-c', 'pack.threads=1', '-c', 'pack.windowMemory=64m', '-c', 'pack.deltaCacheSize=64m',
       '-c', 'core.bigFileThreshold=16m', '-c', 'pack.compression=6', '--no-optional-locks', '-C', str(ROOT)]

def utc():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()

def sha(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for data in iter(lambda: f.read(1024*1024), b''):
            h.update(data)
    return h.hexdigest()

def free():
    s = os.statvfs(ROOT)
    return s.f_bavail * s.f_frsize

def run(args, stdin=None):
    r = subprocess.run(GIT + args, input=stdin, capture_output=True, env=ENV)
    if r.returncode: raise RuntimeError(str(args) + ': ' + r.stderr.decode(errors='replace'))
    return r.stdout

def refs():
    return dict(line.split() for line in run(['for-each-ref', '--format=%(refname) %(objectname)']).decode().splitlines())

def main():
    if (OUT / 'bundle-generation.json').exists() or (OUT / 'conservation-refs-created.json').exists():
        raise RuntimeError('Prior mutation receipt exists; inspect before repeating.')
    floor = 10 * 1024**3; cap = 2 * 1024**3
    if free() < floor + cap + 512 * 1024**2:
        raise RuntimeError('Bundle stage reserve insufficient.')
    screen = json.loads((OUT / 'protected-history-review.json').read_text())
    clearance = json.loads((OUT / 'protected-diagnostic-clearance.json').read_text())
    cleared = json.loads((OUT / 'file-mapping/clearance-summary.json').read_text())
    diagnostic = clearance['path']
    if set(screen['protected_paths']) - {diagnostic} or clearance['pass'] is not True:
        raise RuntimeError('Historical protected-name screen unresolved.')
    if not (OUT / 'file-mapping/cleared-rows.jsonl.gz').is_file():
        raise RuntimeError('Current-file exact-nine clearance rows required.')
    plan = json.loads((OUT / 'lifecycle-plan.json').read_text())
    selected = [w for w in plan['worktrees'] if not w['main']]
    before = refs()
    expected = {w['expected_bundle_conservation_ref']: w['head'] for w in selected}
    expected[PREFIX + 'integrated-product-60999dd'] = plan['integrated_product_baseline']
    expected[PREFIX + 'root-afc8c31'] = plan['root_baseline']
    for w in selected:
        current = subprocess.run(GIT[:-2] + ['-C', w['path'], 'rev-parse', 'HEAD'], capture_output=True, env=ENV, check=True).stdout.decode().strip()
        if current != w['head']: raise RuntimeError('Source HEAD changed before conservation: ' + w['path'])
        if w['branch'] and before.get(w['branch']) != w['head']:
            raise RuntimeError('Original branch ref changed.')
    if any(name.startswith(PREFIX) for name in before):
        raise RuntimeError('Conservation namespace already exists; no overwrite.')
    (OUT / 'all-refs-before-bundle.json').write_text(json.dumps({'captured_utc': utc(), 'refs': before}, indent=2) + '\n')
    updates = 'start\n' + ''.join('create ' + name + ' ' + oid + '\n' for name, oid in sorted(expected.items())) + 'prepare\ncommit\n'
    run(['update-ref', '--stdin'], updates.encode())
    after = refs()
    if after != before | expected: raise RuntimeError('Ref conservation transaction mismatch.')
    identity_refs = dict(expected)
    identity_refs.update({w['branch']: w['head'] for w in selected if w['branch']})
    creation = {'schema': 'balloonspace-worktree-conservation-refs/v1', 'completed_utc': utc(),
                'authorization': '2026-10-14 direct user conserving Git history authorization; root archive-owner allocation',
                'new_conservation_refs': expected, 'bundle_identity_refs': identity_refs,
                'original_refs_unchanged': True, 'all_original_branches_retained': True,
                'source_history_rewrite': False, 'source_worktree_removal': False}
    (OUT / 'conservation-refs-created.json').write_text(json.dumps(creation, indent=2) + '\n')
    target = ARCHIVE / 'shared-worktree-history.bundle.inprogress'
    final = ARCHIVE / 'shared-worktree-history.bundle'
    if target.exists() or final.exists(): raise RuntimeError('Bundle destination exists; no overwrite.')
    args = GIT + ['bundle', 'create', '--version=2', '--progress', str(target)] + sorted(identity_refs)
    receipt = {'schema': 'balloonspace-worktree-bundle-generation/v1', 'started_utc': utc(), 'command': args,
               'status': 'generating', 'stage_cap_bytes': cap, 'free_floor_bytes': floor,
               'free_bytes_before': free(), 'source_heads': 33, 'named_identity_refs': len(identity_refs),
               'original_branches_unchanged': True, 'source_worktrees_preserved': True}
    (OUT / 'bundle-generation.json').write_text(json.dumps(receipt, indent=2) + '\n')
    with (OUT / 'bundle-generation.stdout.txt').open('xb') as stdout, (OUT / 'bundle-generation.stderr.txt').open('xb') as stderr:
        process = subprocess.Popen(args, stdout=stdout, stderr=stderr, env=ENV)
        stop = None; last_print = 0
        while process.poll() is None:
            available = free(); size = target.stat().st_size if target.exists() else 0
            point = {'utc': utc(), 'own_pid': process.pid, 'free_bytes': available, 'bundle_bytes': size}
            with (OUT / 'bundle-space-monitor.jsonl').open('a') as log:
                log.write(json.dumps(point) + '\n')
            if size > cap or available < floor + 512 * 1024**2:
                stop = 'Own bundle cap or reserve margin reached; originals preserved.'
                process.terminate(); break
            if time.monotonic() - last_print > 30:
                print(json.dumps(point), flush=True); last_print = time.monotonic()
            time.sleep(5)
        code = process.wait()
    receipt.update({'completed_utc': utc(), 'exit_code': code, 'stop_reason': stop, 'status': 'failed' if code or stop else 'generated'})
    if not code and not stop:
        os.rename(target, final)
        identity_output = run(['bundle', 'list-heads', str(final)])
        bundle_refs = dict((name, oid) for oid, name in (line.split() for line in identity_output.decode().splitlines()))
        if bundle_refs != identity_refs: raise RuntimeError('Bundle advertised refs differ from exact expected identities.')
        verification = subprocess.run(GIT + ['bundle', 'verify', str(final)], capture_output=True, env=ENV)
        (OUT / 'bundle-verify-source.stdout.txt').write_bytes(verification.stdout)
        (OUT / 'bundle-verify-source.stderr.txt').write_bytes(verification.stderr)
        if verification.returncode: raise RuntimeError('Native bundle verification failed.')
        if refs() != before | expected: raise RuntimeError('Source refs changed during bundle generation.')
        receipt.update({'bundle_path': str(final.relative_to(ROOT)), 'bundle_bytes': final.stat().st_size,
                        'bundle_sha256': sha(final), 'bundle_ref_map': bundle_refs, 'native_verify_exit': verification.returncode,
                        'named_identity_refs_exact': True, 'original_refs_unchanged': True})
    (OUT / 'bundle-generation.json').write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps({'bundle_exit': code, 'status': receipt['status'], 'bundle_bytes': receipt.get('bundle_bytes'), 'free_bytes': free()}), flush=True)
    if code or stop: raise RuntimeError('Bundle stopped safely; preserve partial evidence and source originals.')

if __name__ == '__main__': main()
