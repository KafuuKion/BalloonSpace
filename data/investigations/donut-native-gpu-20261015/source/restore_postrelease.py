"""Restore verified Donut bodies and exact postrelease metadata into a new directory."""
from pathlib import Path
import base64, ctypes, hashlib, json, os, stat, subprocess, sys, tarfile

ROOT = Path(__file__).resolve().parents[1]
MAIN = 'BalloonSpace-Donut-native-current-fixture-metal-v1-20261014.tar.xz'
SUPPLEMENT = 'donut-postrelease-metadata-20261014.tar.xz'
LIB = ctypes.CDLL('/usr/lib/libSystem.B.dylib', use_errno=True)
LIB.listxattr.argtypes = [ctypes.c_char_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_int]
LIB.listxattr.restype = ctypes.c_ssize_t
LIB.getxattr.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_uint32, ctypes.c_int]
LIB.getxattr.restype = ctypes.c_ssize_t
LIB.setxattr.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_uint32, ctypes.c_int]
LIB.removexattr.argtypes = [ctypes.c_char_p, ctypes.c_char_p, ctypes.c_int]

def check(n):
    if n < 0: raise OSError(ctypes.get_errno(), os.strerror(ctypes.get_errno()))
    return n

def attrs(p):
    path = os.fsencode(p); size = check(LIB.listxattr(path, None, 0, 1))
    names = ctypes.create_string_buffer(size)
    check(LIB.listxattr(path, names, size, 1))
    out = {}
    for n in sorted(x for x in names.raw[:size].split(b'\0') if x):
        length = check(LIB.getxattr(path, n, None, 0, 0, 1)); b = ctypes.create_string_buffer(length)
        got = check(LIB.getxattr(path, n, b, length, 0, 1))
        out[os.fsdecode(n)] = base64.b64encode(b.raw[:got]).decode()
    return out

def digest(p):
    h = hashlib.sha256()
    with p.open('rb') as f:
        for b in iter(lambda: f.read(1024 * 1024), b''): h.update(b)
    return h.hexdigest()

def metadata(p):
    s = p.lstat()
    v = {'type': 'directory' if stat.S_ISDIR(s.st_mode) else 'symlink' if stat.S_ISLNK(s.st_mode) else 'file',
         'mode': stat.S_IMODE(s.st_mode), 'uid': s.st_uid, 'gid': s.st_gid,
         'mtime_ns': s.st_mtime_ns, 'flags': getattr(s, 'st_flags', 0),
         'xattrs': attrs(p)}
    if v['type'] == 'file': v.update(bytes=s.st_size, sha256=digest(p))
    if v['type'] == 'symlink': v['target'] = os.readlink(p)
    return v

def safe_extract(archive, destination):
    with tarfile.open(archive) as t:
        for m in t.getmembers():
            p = Path(m.name)
            assert not p.is_absolute() and '..' not in p.parts and (m.isfile() or m.isdir()), m.name
        t.extractall(destination, filter='data')

def restore(destination):
    assert not destination.exists(), 'destination must not exist'
    seals = json.loads((ROOT/'preservation/POSTRELEASE-ARCHIVES.json').read_text())
    for name in [MAIN, SUPPLEMENT]:
        p = ROOT/'preservation'/name
        assert p.stat().st_size == seals[name]['bytes'] and digest(p) == seals[name]['sha256'], name
    subprocess.run([sys.executable, str(ROOT/'source/verify_preservation.py'),
                    str(ROOT/'preservation'/MAIN), str(destination)], check=True)
    restored = destination/ROOT.name
    subprocess.run([sys.executable, str(restored/'source/restore_input.py')], check=True)
    safe_extract(ROOT/'preservation'/SUPPLEMENT, destination)
    inventory = json.loads((destination/'POSTRELEASE-METADATA.json').read_text())
    for name, v in inventory.items():
        p = restored/name
        if v['type'] == 'directory': p.mkdir(parents=True, exist_ok=True)
        elif v['type'] == 'file':
            assert p.is_file() and p.stat().st_size == v['bytes'] and digest(p) == v['sha256'], name
        elif v['type'] == 'symlink': assert p.is_symlink() and os.readlink(p) == v['target'], name
    for name in sorted(inventory, key=lambda n: n.count('/'), reverse=True):
        v = inventory[name]; p = restored/name; s = p.lstat()
        if (s.st_uid, s.st_gid) != (v['uid'], v['gid']): os.chown(p, v['uid'], v['gid'], follow_symlinks=False)
        os.chmod(p, v['mode'], follow_symlinks=False)
        for n in attrs(p):
            if n not in v['xattrs']: check(LIB.removexattr(os.fsencode(p), os.fsencode(n), 1))
        for n, b in v['xattrs'].items():
            value = base64.b64decode(b)
            check(LIB.setxattr(os.fsencode(p), os.fsencode(n), value, len(value), 0, 1))
        if getattr(p.lstat(), 'st_flags', 0) != v['flags']: os.chflags(p, v['flags'], follow_symlinks=False)
        os.utime(p, ns=(s.st_atime_ns, v['mtime_ns']), follow_symlinks=False)
    failures = [n for n, v in inventory.items() if metadata(restored/n) != v]
    assert not failures, failures
    print(json.dumps({'restored': str(restored), 'verifiedCurrentPaths': len(inventory),
                      'verifiedCurrentFiles': sum(v['type']=='file' for v in inventory.values()),
                      'metadata': 'mode uid gid ns-mtime flags all-known-xattrs', 'failures': failures}))

if __name__ == '__main__':
    assert len(sys.argv) == 2, 'usage: restore_postrelease.py NEW_DESTINATION'
    restore(Path(sys.argv[1]).resolve())
