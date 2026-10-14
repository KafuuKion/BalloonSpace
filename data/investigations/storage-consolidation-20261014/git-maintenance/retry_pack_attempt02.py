#!/usr/bin/env python3
"""Approved retry after sandbox blocked native Git's temporary-pack creation."""
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import subprocess
import time

ROOT = Path('~/Documents/Dev/BalloonSpace')
OUT = ROOT / 'data/investigations/storage-consolidation-20261014/git-maintenance'
M = runpy.run_path(str(OUT / 'inventory_and_pack.py'), run_name='conservation_helpers')
GIT = M['GIT']; ENV = dict(M['ENV'], GIT_NO_REPLACE_OBJECTS='1')
utc = M['utc']; sha = M['sha']; state = M['state']

def write(name, value):
    (OUT / name).write_text(json.dumps(value, indent=2) + '\n')

def main():
    if (OUT / 'pack-generation-attempt-02.json').exists():
        raise RuntimeError('Attempt02 receipt exists; no automatic rerun.')
    previous = json.loads((OUT / 'pack-generation.json').read_text())
    if previous['exit_code'] != 128 or previous['packs']:
        raise RuntimeError('Unexpected first attempt; inspect before retry.')
    inventory = json.loads((OUT / 'inventory-before.json').read_text())
    pinned = json.loads((OUT / 'reference-state-before.json').read_text())
    fresh = state()
    if {k: v for k, v in pinned.items() if k != 'captured_utc'} != {k: v for k, v in fresh.items() if k != 'captured_utc'}:
        raise RuntimeError('Paused ref/index/admin state changed before retry.')
    top = []
    for path in sorted((ROOT / '.git/objects').iterdir()):
        allowed = path.is_dir() and not path.is_symlink() and (path.name in ['info', 'pack'] or re.fullmatch('[0-9a-f]{2}', path.name))
        if path.name == 'maintenance.lock' and path.is_file() and not path.is_symlink() and path.stat().st_size == 0:
            preserved = json.loads((OUT / 'retained-auxiliary-before.json').read_text())
            s = path.stat()
            allowed = (s.st_ino == preserved['inode'] and s.st_mtime_ns == preserved['mtime_ns'] and sha(path) == preserved['sha256'])
        top.append({'name': path.name, 'kind': 'directory' if path.is_dir() else 'file', 'allowed': bool(allowed)})
    write('object-top-namespace-before-attempt02.json', top)
    if not all(row['allowed'] for row in top):
        raise RuntimeError('Unclassified object top namespace.')
    if (ROOT / '.git/objects/info/alternates').exists():
        raise RuntimeError('Alternates appeared.')
    selected = (OUT / 'selected-loose-ids.txt').read_text().splitlines()
    for oid in selected:
        if not (ROOT / '.git/objects' / oid[:2] / oid[2:]).is_file():
            raise RuntimeError(f'Pinned loose object disappeared: {oid}')
    for old in inventory['old_packs']:
        if sha(ROOT / old['path']) != old['sha256']:
            raise RuntimeError('Preexisting packed blob representation changed.')
    handles = subprocess.run(['/usr/sbin/lsof', '-n', '-P', '-Fpcfatn', '+D', str(ROOT / '.git/objects')], capture_output=True, timeout=50)
    (OUT / 'object-handles-before-attempt02.txt').write_bytes(handles.stdout)
    (OUT / 'object-handles-before-attempt02.stderr.txt').write_bytes(handles.stderr)
    # Concurrent sourcefsck may read immutable loose objects; writable handles block.
    if handles.returncode not in [0, 1] or handles.stderr or b'aw\n' in handles.stdout or b'au\n' in handles.stdout:
        raise RuntimeError('Incomplete handle check or writable object handle.')
    free = os.statvfs(ROOT).f_bavail * os.statvfs(ROOT).f_frsize
    if free < 14 * 1024**3:
        raise RuntimeError('Less than10GiBfloor plus4GiBgeneration budget.')
    candidate = OUT / 'native-pack-candidate-attempt02'
    candidate.mkdir()
    args = GIT[:1] + ['-c', 'core.bigFileThreshold=16m'] + GIT[1:] + ['pack-objects', '--threads=1', '--window=10', '--window-memory=64m', '--depth=30', '--compression=6', '--delta-base-offset', '--progress', str(candidate / 'pack')]
    receipt = {'schema': 'balloonspace-conserving-pack-attempt02/v1', 'started_utc': utc(), 'command': args,
               'exact_selected_loose_objects': len(selected), 'all_original_packs_preserved': True,
               'reference_and_index_state_unchanged': True, 'free_bytes_before_generation': free,
               'cleanup_performed': False, 'source_failure_receipt': 'pack-generation.json', 'status': 'generating'}
    write('pack-generation-attempt-02.json', receipt)
    print(json.dumps({'pack_attempt02_started': True, 'selected': len(selected), 'free_bytes': free}), flush=True)
    with (OUT / 'selected-loose-ids.txt').open('rb') as ids, (OUT / 'pack-generation-attempt02.stdout.txt').open('wb') as stdout, (OUT / 'pack-generation-attempt02.stderr.txt').open('wb') as stderr, (OUT / 'pack-generation-attempt02-space.jsonl').open('a') as spaces:
        process = subprocess.Popen(args, stdin=ids, stdout=stdout, stderr=stderr, env=ENV)
        tick = 0
        while process.poll() is None:
            free = os.statvfs(ROOT).f_bavail * os.statvfs(ROOT).f_frsize
            observation = {'utc': utc(), 'free_bytes': free, 'own_pack_pid': process.pid,
                           'candidate_bytes': sum(path.stat().st_size for path in candidate.iterdir())}
            spaces.write(json.dumps(observation) + '\n'); spaces.flush()
            if tick % 3 == 0:
                print(json.dumps(observation), flush=True)
            if free < 10 * 1024**3 + 512 * 1024**2:
                process.terminate()
                receipt['low_space_stop'] = observation
                break
            time.sleep(10)
            tick += 1
        code = process.wait()
    receipt['exit_code'] = code; receipt['completed_utc'] = utc(); receipt['status'] = 'generated' if code == 0 else 'failed'
    receipt['packs'] = []
    for path in sorted(candidate.iterdir()):
        s = path.stat()
        receipt['packs'].append({'path': str(path.relative_to(ROOT)), 'bytes': s.st_size, 'sha256': sha(path), 'inode': s.st_ino, 'device': s.st_dev})
    write('pack-generation-attempt-02.json', receipt)
    print(json.dumps({'pack_attempt02_exit': code, 'candidate_bytes': sum(row['bytes'] for row in receipt['packs']), 'cleanup_performed': False}), flush=True)
    if code:
        raise RuntimeError('Native pack generation failed; originals retained.')

if __name__ == '__main__':
    main()
