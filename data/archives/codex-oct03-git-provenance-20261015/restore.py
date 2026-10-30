#!/usr/bin/env python3
"""Restore four historical bare repos into a NEW directory; never change originals.

Native object identities, rather than historical pack bytes, are the conserved
Git payload. Non-object files and their metadata are restored exactly.
"""
import ctypes
import hashlib
import json
import os
from pathlib import Path
import shutil
import stat
import struct
import subprocess
import sys

ARCHIVE = Path(__file__).resolve().parent
PROJECT = ARCHIVE.parents[2]
ENV = {**os.environ, 'GIT_OPTIONAL_LOCKS': '0', 'GIT_CONFIG_NOSYSTEM': '1',
       'GIT_CONFIG_GLOBAL': '/dev/null', 'GIT_NO_REPLACE_OBJECTS': '1'}
LIB = ctypes.CDLL(None, use_errno=True)
LIB.listxattr.argtypes = [ctypes.c_char_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_int]
LIB.listxattr.restype = ctypes.c_ssize_t
LIB.getxattr.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_uint32, ctypes.c_int]
LIB.getxattr.restype = ctypes.c_ssize_t
class AttrList(ctypes.Structure):
    _fields_ = [('bitmapcount', ctypes.c_ushort), ('reserved', ctypes.c_ushort),
                ('commonattr', ctypes.c_uint32), ('volattr', ctypes.c_uint32),
                ('dirattr', ctypes.c_uint32), ('fileattr', ctypes.c_uint32), ('forkattr', ctypes.c_uint32)]
LIB.fgetattrlist.argtypes = [ctypes.c_int, ctypes.POINTER(AttrList), ctypes.c_void_p, ctypes.c_size_t, ctypes.c_ulong]
LIB.fgetattrlist.restype = ctypes.c_int
LIB.fsetattrlist.argtypes = [ctypes.c_int, ctypes.POINTER(AttrList), ctypes.c_void_p, ctypes.c_size_t, ctypes.c_ulong]
LIB.fsetattrlist.restype = ctypes.c_int

def birthtime(path, value=None):
    fd = os.open(path, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        al = AttrList(5, 0, 0x200, 0, 0, 0, 0)
        if value is not None:
            data = ctypes.create_string_buffer(struct.pack('=qq', value//10**9, value%10**9), 16)
            ck(LIB.fsetattrlist(fd, ctypes.byref(al), data, 16, 0))
        buf = ctypes.create_string_buffer(20)
        ck(LIB.fgetattrlist(fd, ctypes.byref(al), buf, 20, 0))
        assert struct.unpack_from('=I', buf.raw)[0] == 20
        sec, ns = struct.unpack_from('=qq', buf.raw, 4)
        return sec*10**9+ns
    finally:
        os.close(fd)

def ck(n):
    if n < 0:
        raise OSError(ctypes.get_errno(), os.strerror(ctypes.get_errno()))
    return n

def attrs(p):
    p = os.fsencode(p)
    n = ck(LIB.listxattr(p, None, 0, 1))
    buf = ctypes.create_string_buffer(n)
    n = ck(LIB.listxattr(p, buf, n, 1))
    result = {}
    for name in sorted(x for x in buf.raw[:n].split(b'\0') if x):
        n = ck(LIB.getxattr(p, name, None, 0, 0, 1))
        value = ctypes.create_string_buffer(n)
        n = ck(LIB.getxattr(p, name, value, n, 0, 1))
        result[name.decode()] = {'size': n, 'sha256': hashlib.sha256(value.raw[:n]).hexdigest()}
    return result

def digest(p):
    h = hashlib.sha256()
    with p.open('rb') as f:
        for b in iter(lambda: f.read(4*1024*1024), b''):
            h.update(b)
    return h.hexdigest()

def run(args, **kwargs):
    return subprocess.run([str(x) for x in args], env=ENV, check=True, **kwargs)

def extract(archive, dest):
    dest.mkdir(parents=True, exist_ok=False)
    run(['/opt/homebrew/bin/xz', '-t', archive])
    run(['/usr/bin/bsdtar', '--mac-metadata', '--acls', '--fflags', '--xattrs', '-xpf', archive, '-C', dest])

def git(repo, *args, **kwargs):
    return run(['/usr/bin/git', '-C', repo, *args], **kwargs)

def main():
    if len(sys.argv) != 2:
        raise SystemExit('Usage: python3 restore.py /absolute/NEW/empty-restore-directory')
    dest = Path(sys.argv[1]).absolute()
    assert not dest.exists(), 'Destination must not exist; no overlay allowed'
    assert os.statvfs(dest.parent).f_bavail*os.statvfs(dest.parent).f_frsize > 13*1024**3
    identity = json.loads((ARCHIVE/'identity.json').read_text())
    base = PROJECT / identity['base']['path']
    assert digest(base) == identity['base']['sha256']
    for name, row in identity.items():
        if name != 'base':
            assert digest(ARCHIVE/name) == row['sha256'], name
    dest.mkdir()
    extract(base, dest/'base')
    extract(ARCHIVE/'additional-objects.tar.xz', dest/'additional')
    extract(ARCHIVE/'controls.tar.xz', dest/'repos')
    donor = dest/'base/bundle-verify.git'
    for src in sorted((dest/'additional').glob('*.pack')):
        h = src.stem.rsplit('-', 1)[1]
        target = donor/'objects/pack'/('pack-'+h+'.pack')
        assert not target.exists()
        shutil.copy2(src, target)
        run(['/usr/bin/git', 'index-pack', '-o', target.with_suffix('.idx'), target], capture_output=True)
    recovery = dest/'additional/recovery'
    ledger = json.loads((recovery/'preservation-ledger.json').read_text())
    results = []
    for item in ledger:
        label = item['label']
        repo = dest/'repos'/item['relative']
        source = json.loads((recovery/(label+'-files.json')).read_text())
        expected = (recovery/(label+'-objects.tsv')).read_text().splitlines()
        oids = [x.split()[0] for x in expected]
        temporary = repo/'objects/pack/restoring.pack'
        with temporary.open('xb') as out:
            git(donor, 'pack-objects', '--stdout', '--threads=2', '--compression=6', '--window=10',
                '--depth=50', input=('\n'.join(oids)+'\n').encode(), stdout=out, stderr=subprocess.PIPE)
        with temporary.open('rb') as f:
            f.seek(-20, 2)
            h = f.read().hex()
        pack = repo/'objects/pack'/('pack-'+h+'.pack')
        temporary.rename(pack)
        run(['/usr/bin/git', 'index-pack', '-o', pack.with_suffix('.idx'), pack], capture_output=True)
        # Adding regenerated storage modifies parent mtimes. Restore the captured
        # directory times after all writes, leaving source metadata untouched.
        for row in reversed(source):
            if row['role'] == 'exact-control':
                assert birthtime(repo/row['path'], row['birthtime_ns']) == row['birthtime_ns']
            if row['kind'] == 'dir':
                p = repo/row['path']
                os.utime(p, ns=(row['mtime_ns'], row['mtime_ns']))
        got = sorted(git(repo, 'cat-file', '--batch-all-objects', '--batch-check=%(objectname) %(objecttype) %(objectsize)', capture_output=True).stdout.decode().splitlines())
        assert got == expected, (label, 'object inventory mismatch')
        before = json.loads((recovery/(label+'-git-state.json')).read_text())
        checks = {}
        for name, args in [('refs', ['for-each-ref', '--format=%(objectname) %(refname)']),
                           ('fsck', ['fsck', '--full', '--no-progress']),
                           ('unreachable', ['fsck', '--unreachable', '--full', '--no-progress'])]:
            r = subprocess.run(['/usr/bin/git', '-C', str(repo), *args], env=ENV, capture_output=True, text=True)
            checks[name] = {'returncode': r.returncode, 'stdout': r.stdout, 'stderr': r.stderr}
            assert checks[name] == before[name], (label, name, checks[name], before[name])
        mismatches = []
        controls = [r for r in source if r['role'] == 'exact-control']
        for row in controls:
            p = repo/row['path']
            s = p.lstat()
            actual = dict(mode=stat.S_IMODE(s.st_mode), uid=s.st_uid, gid=s.st_gid,
                          mtime_ns=s.st_mtime_ns, birthtime_ns=birthtime(p),
                          flags=s.st_flags, xattrs=attrs(p),
                          acl=run(['/bin/ls', '-lde', p], capture_output=True, text=True).stdout.splitlines()[1:])
            if row['kind'] == 'file':
                actual.update(size=s.st_size, sha256=digest(p))
            for key, val in actual.items():
                if val != row[key]:
                    mismatches.append({'path': row['path'], 'field': key, 'expected': row[key], 'actual': val})
        result = dict(label=label, objects=len(got), exact_object_inventory=True,
                      refs_fsck_unreachable_equal=True, exact_control_entries=len(controls),
                      control_metadata_mismatches=mismatches, generated_pack_bytes=pack.stat().st_size,
                      generated_pack_sha256=digest(pack), git_checks=checks)
        results.append(result)
        (dest/'verification.json').write_text(json.dumps(results, indent=2)+'\n')
        print('RESTORED', label, len(got), 'objects,', len(mismatches), 'control metadata mismatches', flush=True)
        assert not mismatches, (label, mismatches)
    print('PASS: all four independent native-object/control restorations match.', flush=True)

if __name__ == '__main__':
    main()
