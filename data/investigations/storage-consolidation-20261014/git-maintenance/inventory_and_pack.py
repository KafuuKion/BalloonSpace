#!/usr/bin/env python3
"""Capture all native Git objects and generate a non-thin, all-loose-ID pack."""
import datetime
import gzip
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import time

ROOT = Path('~/Documents/Dev/BalloonSpace')
GITDIR = ROOT / '.git'
OUT = ROOT / 'data/investigations/storage-consolidation-20261014/git-maintenance'
ENV = dict(os.environ, GIT_OPTIONAL_LOCKS='0')
for key in ['GIT_DIR', 'GIT_COMMON_DIR', 'GIT_OBJECT_DIRECTORY', 'GIT_ALTERNATE_OBJECT_DIRECTORIES', 'GIT_INDEX_FILE', 'GIT_WORK_TREE']:
    ENV.pop(key, None)
GIT = ['/usr/bin/git', '-c', 'gc.auto=0', '-c', 'maintenance.auto=false', '--no-optional-locks', '-C', str(ROOT)]

def utc():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()

def sha(path):
    h = hashlib.sha256()
    with path.open('rb') as stream:
        for data in iter(lambda: stream.read(1024 * 1024), b''):
            h.update(data)
    return h.hexdigest()

def run(args, input_data=None, allowed=(0,)):
    r = subprocess.run(GIT + args, input=input_data, capture_output=True, env=ENV)
    if r.returncode not in allowed:
        raise RuntimeError(f'{args}: {r.returncode}: {r.stderr.decode(errors="replace")}')
    return r

def write(name, value):
    (OUT / name).write_text(json.dumps(value, indent=2) + '\n')

def state():
    refs = run(['for-each-ref', '--format=%(refname) %(objectname) %(objecttype)']).stdout
    registrations = run(['worktree', 'list', '--porcelain']).stdout
    paths = []
    for name in ['HEAD', 'ORIG_HEAD', 'FETCH_HEAD', 'MERGE_HEAD', 'REBASE_HEAD', 'CHERRY_PICK_HEAD', 'REVERT_HEAD', 'AUTO_MERGE', 'BISECT_EXPECTED_REV', 'index', 'packed-refs', 'shallow']:
        p = GITDIR / name
        if p.is_file(): paths.append(p)
    for subtree in ['refs', 'logs', 'worktrees']:
        base = GITDIR / subtree
        if base.exists():
            for parent, directories, files in os.walk(base, followlinks=False):
                for name in files:
                    p = Path(parent) / name
                    if not p.is_symlink(): paths.append(p)
    files = []
    indexes = []
    reflog_ids = set()
    for path in sorted(set(paths)):
        s = path.stat()
        row = {'path': str(path.relative_to(GITDIR)), 'bytes': s.st_size, 'sha256': sha(path), 'inode': s.st_ino,
               'device': s.st_dev, 'mode': s.st_mode, 'uid': s.st_uid, 'gid': s.st_gid, 'mtime_ns': s.st_mtime_ns}
        files.append(row)
        if path.name == 'index':
            env = dict(ENV, GIT_INDEX_FILE=str(path))
            r = subprocess.run(GIT + ['ls-files', '--stage', '-z'], capture_output=True, env=env, check=True)
            ids = set()
            for line in r.stdout.split(b'\0'):
                if line:
                    fields = line.split(b'\t', 1)[0].split()
                    if len(fields) == 3 and fields[1] != b'0' * 40: ids.add(fields[1].decode())
            indexes.append({'path': row['path'], 'sha256': row['sha256'], 'object_ids': sorted(ids)})
        if '/logs/' in '/' + row['path'] or row['path'].startswith('logs/'):
            for line in path.read_bytes().splitlines():
                for value in line.split(b' ', 2)[:2]:
                    if re.fullmatch(b'[0-9a-f]{40}', value) and value != b'0' * 40:
                        reflog_ids.add(value.decode())
    return {'captured_utc': utc(), 'refs_text': refs.decode(), 'registrations_text': registrations.decode(),
            'files': files, 'index_references': indexes, 'reflog_object_ids': sorted(reflog_ids)}

def main():
    if (OUT / 'pack-generation.json').exists():
        raise RuntimeError('A generation receipt already exists; inspect before restarting.')
    if (GITDIR / 'objects/info/alternates').exists() or ENV.get('GIT_ALTERNATE_OBJECT_DIRECTORIES'):
        raise RuntimeError('Alternates require an explicit broader conservation plan.')
    if run(['rev-parse', '--show-object-format']).stdout.strip() != b'sha1':
        raise RuntimeError('Expected native sha1 object format.')
    free = os.statvfs(ROOT).f_bavail * os.statvfs(ROOT).f_frsize
    if free < 10 * 1024**3 + 4 * 1024**3:
        raise RuntimeError('Below10GiBfloor plus4GiB pack-generation reserve.')
    before_state = state()
    write('reference-state-before.json', before_state)
    loose = []
    unexpected = []
    for directory in sorted((GITDIR / 'objects').iterdir()):
        if not directory.is_dir() or not re.fullmatch('[0-9a-f]{2}', directory.name): continue
        for path in sorted(directory.iterdir()):
            if re.fullmatch('[0-9a-f]{38}', path.name) and path.is_file() and not path.is_symlink():
                s = path.stat()
                loose.append({'object_id': directory.name + path.name, 'path': str(path.relative_to(ROOT)), 'bytes': s.st_size,
                              'allocated_bytes': s.st_blocks * 512, 'inode': s.st_ino, 'device': s.st_dev,
                              'mode': s.st_mode, 'uid': s.st_uid, 'gid': s.st_gid, 'mtime_ns': s.st_mtime_ns})
            else: unexpected.append(str(path.relative_to(ROOT)))
    with gzip.open(OUT / 'loose-object-files-before.jsonl.gz', 'wt') as stream:
        for row in loose: stream.write(json.dumps(row, sort_keys=True, separators=(',', ':')) + '\n')
    selected = sorted(row['object_id'] for row in loose)
    (OUT / 'selected-loose-ids.txt').write_text('\n'.join(selected) + '\n')
    old_packs = []
    packed_ids = set()
    for path in sorted((GITDIR / 'objects/pack').iterdir()):
        if path.is_file():
            s = path.stat()
            old_packs.append({'path': str(path.relative_to(ROOT)), 'bytes': s.st_size, 'sha256': sha(path), 'inode': s.st_ino, 'device': s.st_dev, 'mode': s.st_mode})
        if path.suffix == '.idx':
            with path.open('rb') as stream:
                result = subprocess.run(['/usr/bin/git', 'show-index'], stdin=stream, capture_output=True, env=ENV, check=True)
            packed_ids.update(line.split()[1].decode() for line in result.stdout.splitlines())
    all_ids = sorted(set(selected) | packed_ids)
    (OUT / 'all-object-ids-before.txt').write_text('\n'.join(all_ids) + '\n')
    metadata = run(['cat-file', '--batch-check=%(objectname) %(objecttype) %(objectsize) %(objectsize:disk)'], ('\n'.join(all_ids) + '\n').encode()).stdout
    (OUT / 'all-object-metadata-before.txt').write_bytes(metadata)
    if any(len(line.split()) != 4 or line.split()[1] not in [b'blob', b'tree', b'commit', b'tag'] for line in metadata.splitlines()):
        raise RuntimeError('Missing/invalid source object metadata.')
    inventory = {'schema': 'balloonspace-complete-native-object-inventory/v1', 'captured_utc': utc(),
                 'selected_loose_count': len(selected), 'packed_object_count': len(packed_ids), 'all_unique_objects': len(all_ids),
                 'selected_loose_file_bytes': sum(row['bytes'] for row in loose), 'selected_loose_allocated_bytes': sum(row['allocated_bytes'] for row in loose),
                 'unrecognized_loose_entries': unexpected, 'old_packs': old_packs, 'free_bytes_before_generation': free,
                 'refs_sha256': hashlib.sha256(before_state['refs_text'].encode()).hexdigest(),
                 'reflog_references': len(before_state['reflog_object_ids']), 'index_reference_stores': len(before_state['index_references'])}
    write('inventory-before.json', inventory)
    if unexpected:
        raise RuntimeError('Unexpected loose namespace entries; classify before packing.')
    fresh = state()
    if {k: v for k, v in fresh.items() if k != 'captured_utc'} != {k: v for k, v in before_state.items() if k != 'captured_utc'}:
        raise RuntimeError('Reference/index/admin state changed during inventory.')
    print(json.dumps({'inventory_complete': True, 'loose': len(selected), 'all_ids': len(all_ids), 'source_allocated_bytes': inventory['selected_loose_allocated_bytes'], 'free_bytes': free}), flush=True)
    candidate = OUT / 'native-pack-candidate'
    candidate.mkdir()
    args = GIT[:1] + ['-c', 'core.bigFileThreshold=16m'] + GIT[1:] + ['pack-objects', '--threads=1', '--window=10', '--window-memory=64m', '--depth=30', '--compression=6', '--delta-base-offset', '--progress', str(candidate / 'pack')]
    started = utc()
    with (OUT / 'selected-loose-ids.txt').open('rb') as ids, (OUT / 'pack-generation.stdout.txt').open('wb') as stdout, (OUT / 'pack-generation.stderr.txt').open('wb') as stderr:
        result = subprocess.run(args, stdin=ids, stdout=stdout, stderr=stderr, env=ENV)
    receipt = {'schema': 'balloonspace-all-loose-id-pack-generation/v1', 'started_utc': started, 'completed_utc': utc(), 'exit_code': result.returncode,
               'command': args, 'selected_loose_count': len(selected), 'packs': [], 'cleanup_performed': False}
    for path in sorted(candidate.iterdir()):
        s = path.stat()
        receipt['packs'].append({'path': str(path.relative_to(ROOT)), 'bytes': s.st_size, 'sha256': sha(path), 'inode': s.st_ino, 'device': s.st_dev})
    write('pack-generation.json', receipt)
    print(json.dumps({'pack_generation_exit': result.returncode, 'candidate_bytes': sum(row['bytes'] for row in receipt['packs']), 'cleanup_performed': False}), flush=True)
    if result.returncode:
        raise RuntimeError('Pack generation failed; originals remain intact.')

if __name__ == '__main__':
    main()
