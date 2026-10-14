#!/usr/bin/env python3
"""Prepare a fresh group-aware extraction directory; restore pinned owners/modes/ns mtimes.

This companion never executes archive payloads or follows their symbolic links.
It changes only an exact inventory-matching extracted image owned by the source UID.
"""
import argparse, hashlib, json, os, stat
from pathlib import Path, PurePosixPath

MANIFEST_SHA256 = 'f3fa7cad1af9d2c4bf7436b00eceae69303c22f64cad581c4a525653607bd580'
SOURCE_UID = 504
EXTRA = '__CONSOLIDATION_XATTRS__.json'
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--prepare', action='store_true', help='create a NEW empty extraction directory with the required group')
parser.add_argument('root', type=Path)
args = parser.parse_args()
packet = Path(__file__).resolve().parent
raw = (packet/'source-manifest.json').read_bytes()
assert hashlib.sha256(raw).hexdigest() == MANIFEST_SHA256, 'immutable source-manifest pin mismatch'
data = json.loads(raw)
expected = {}
for item in data['items']:
    for row in item['manifest']:
        name = item['member_root'] + ('/'+row['path'] if row['path'] != '.' else '')
        p = PurePosixPath(name)
        assert not p.is_absolute() and '..' not in p.parts and str(p) != '.'
        assert name not in expected and row['uid'] == SOURCE_UID and row['gid'] in {0,20}
        assert row['type'] in {'dir','file','link','fifo'}
        expected[name] = row
assert os.getuid() == SOURCE_UID, 'run as the original source owner; no privilege escalation is needed or performed'
needs_group0 = any(row['gid'] == 0 for row in expected.values())
required_group = 0 if needs_group0 else 20
requested = args.root.absolute()
assert not requested.is_symlink(), 'extraction root cannot be a symbolic link'
if args.prepare:
    assert not requested.exists(), 'prepare refuses an existing destination'
    parent = requested.parent.resolve(strict=True)
    assert parent.stat().st_uid == SOURCE_UID, 'use a parent owned by the source user'
    if needs_group0:
        assert parent.stat().st_gid == 0, 'this mixed-group packet requires a fresh child beneath the durable group-0 recovery parent'
    root = parent/requested.name
    root.mkdir()
    if not needs_group0:
        os.chown(root, -1, 20)
    assert root.stat().st_uid == SOURCE_UID and root.stat().st_gid == required_group
    assert not any(root.iterdir())
    print(f'Created new empty extraction directory with UID {SOURCE_UID}/GID {required_group}.')
    raise SystemExit(0)

root = requested.resolve(strict=True)
assert root.is_dir() and root.stat().st_uid == SOURCE_UID and root.stat().st_gid == required_group, 'incorrect extraction root owner/group'
required = set(expected)|({EXTRA} if any('extended_attributes' in item for item in data['items']) else set())
allowed = set(required)
for name in required:
    allowed.update(str(p) for p in PurePosixPath(name).parents if str(p) != '.')
actual = set()
def walk(path):
    for p in path.iterdir():
        actual.add(p.relative_to(root).as_posix())
        s = p.lstat()
        if stat.S_ISDIR(s.st_mode): walk(p)
walk(root)
assert required <= actual <= allowed, 'unexpected/missing inventory: refuse metadata mutation'
for name, row in expected.items():
    p = root/name
    for ancestor in PurePosixPath(name).parents:
        if str(ancestor) != '.':
            assert stat.S_ISDIR((root/str(ancestor)).lstat().st_mode), 'refuse traversal through a symbolic link'
    s = p.lstat()
    kind = 'file' if stat.S_ISREG(s.st_mode) else 'dir' if stat.S_ISDIR(s.st_mode) else 'link' if stat.S_ISLNK(s.st_mode) else 'fifo' if stat.S_ISFIFO(s.st_mode) else 'unsupported'
    assert kind == row['type'] and s.st_uid == SOURCE_UID, 'type/owner mismatch: refuse metadata mutation'
    if row['type'] == 'link': assert os.readlink(p) == row['target'], 'literal symbolic link target mismatch'
    if row['type'] == 'file': assert s.st_size == row['bytes'], 'file size mismatch'
    if row['gid'] == 0:
        assert s.st_gid == 0, 'group-0 inheritance failed; never silently replace source group-0 metadata'
for name, row in sorted(expected.items(), key=lambda pair:len(PurePosixPath(pair[0]).parts), reverse=True):
    p = root/name
    s = p.lstat()
    if s.st_gid != row['gid']:
        assert row['gid'] == 20
        os.chown(p, -1, 20, follow_symlinks=False)
    if stat.S_IMODE(s.st_mode) != row['mode']:
        os.chmod(p, row['mode'], follow_symlinks=False)
    os.utime(p, ns=(s.st_atime_ns,row['mtime_ns']), follow_symlinks=False)
for name,row in expected.items():
    s = (root/name).lstat()
    assert s.st_uid == row['uid'] and s.st_gid == row['gid']
    assert stat.S_IMODE(s.st_mode) == row['mode'] and s.st_mtime_ns == row['mtime_ns']
print(f'Restored and verified pinned UID/GID/modes/ns mtimes for {len(expected)} source members.')
