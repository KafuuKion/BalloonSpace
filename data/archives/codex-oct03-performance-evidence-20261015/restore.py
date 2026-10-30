#!/usr/bin/env python3
"""Recover exact October03 performance evidence from the unchanged delivery.

The delivery's content deduplication has its own hardlinks. Materialize the
recorded original inode groups independently, then restore original metadata.
"""
import ctypes
import hashlib
import json
import lzma
import os
from pathlib import Path
import shutil
import stat
import struct
import subprocess
import sys
import tarfile
from collections import Counter

ARCHIVE = Path(__file__).resolve().parent
LIB = ctypes.CDLL(None, use_errno=True)
class AttrList(ctypes.Structure):
    _fields_ = [('bitmapcount', ctypes.c_ushort), ('reserved', ctypes.c_ushort),
                ('commonattr', ctypes.c_uint32), ('volattr', ctypes.c_uint32),
                ('dirattr', ctypes.c_uint32), ('fileattr', ctypes.c_uint32), ('forkattr', ctypes.c_uint32)]
LIB.fgetattrlist.argtypes = [ctypes.c_int, ctypes.POINTER(AttrList), ctypes.c_void_p, ctypes.c_size_t, ctypes.c_ulong]
LIB.fgetattrlist.restype = ctypes.c_int
LIB.fsetattrlist.argtypes = [ctypes.c_int, ctypes.POINTER(AttrList), ctypes.c_void_p, ctypes.c_size_t, ctypes.c_ulong]
LIB.fsetattrlist.restype = ctypes.c_int
LIB.listxattr.argtypes = [ctypes.c_char_p, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_int]
LIB.listxattr.restype = ctypes.c_ssize_t

def ck(n):
    if n < 0:
        raise OSError(ctypes.get_errno(), os.strerror(ctypes.get_errno()))
    return n

def birthtime(p, value=None):
    fd = os.open(p, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        al = AttrList(5, 0, 0x200, 0, 0, 0, 0)
        if value is not None:
            buf = ctypes.create_string_buffer(struct.pack('=qq', value//10**9, value%10**9), 16)
            ck(LIB.fsetattrlist(fd, ctypes.byref(al), buf, 16, 0))
        buf = ctypes.create_string_buffer(20)
        ck(LIB.fgetattrlist(fd, ctypes.byref(al), buf, 20, 0))
        sec, ns = struct.unpack_from('=qq', buf.raw, 4)
        return sec*10**9+ns
    finally:
        os.close(fd)

def digest(p):
    h = hashlib.sha256()
    with p.open('rb') as f:
        for b in iter(lambda: f.read(4*1024*1024), b''):
            h.update(b)
    return h.hexdigest()

def main():
    if len(sys.argv) not in (2, 3):
        raise SystemExit('Usage: python3 restore.py /absolute/NEW/directory [carrier-override-for-pre-move-verification]')
    dest = Path(sys.argv[1]).absolute()
    assert not dest.exists()
    assert os.statvfs(dest.parent).f_bavail*os.statvfs(dest.parent).f_frsize > 14*1024**3
    identity = json.loads((ARCHIVE/'identity.json').read_text())
    carrier = Path(sys.argv[2]) if len(sys.argv) == 3 else ARCHIVE/identity['carrier']['file']
    assert digest(carrier) == identity['carrier']['sha256']
    metadata = ARCHIVE/'source-metadata.json.xz'
    assert digest(metadata) == identity['metadata']['sha256']
    rows = json.loads(lzma.decompress(metadata.read_bytes()))
    assert all(not x['xattrs'] and not x['acl'] and x['flags']==0 for x in rows)
    files = [x for x in rows if x['kind']=='file']
    prefix = identity['member_root']+'/evidence/'
    with tarfile.open(carrier) as tar:
        members = {m.name: m for m in tar.getmembers()}
    def canonical(name):
        seen = set()
        while members[name].islnk():
            assert name not in seen
            seen.add(name)
            name = members[name].linkname
        assert members[name].isfile()
        return name
    needed = {}
    for row in files:
        name = canonical(prefix+row['path'])
        if name in needed:
            assert needed[name]['sha256']==row['sha256']
        needed[name] = row
    dest.mkdir()
    content = dest/'content'
    content.mkdir()
    with tarfile.open(carrier, mode='r|xz') as tar:
        for m in tar:
            if m.name not in needed:
                continue
            row = needed[m.name]
            p = content/row['sha256']
            if not p.exists():
                with p.open('xb') as out:
                    shutil.copyfileobj(tar.extractfile(m), out, 4*1024*1024)
            assert p.stat().st_size==row['size'] and digest(p)==row['sha256']
    restored = dest/'restored'
    restored.mkdir()
    for row in rows:
        assert '..' not in Path(row['path']).parts and not Path(row['path']).is_absolute()
        if row['kind']=='dir':
            (restored/row['path']).mkdir(parents=True, exist_ok=True)
    groups = {}
    for row in files:
        p = restored/row['path']
        key = (row['dev'],row['ino'])
        if key in groups:
            os.link(groups[key],p)
        else:
            shutil.copyfile(content/row['sha256'],p)
            groups[key]=p
    for row in reversed(rows):
        p = restored/row['path']
        assert p.stat().st_uid==row['uid'] and p.stat().st_gid==row['gid']
        os.chmod(p,row['mode'])
        birthtime(p,row['birthtime_ns'])
        os.utime(p,ns=(row['mtime_ns'],row['mtime_ns']))
    selected_links = Counter((x['dev'],x['ino']) for x in files)
    errors=[]
    for row in rows:
        p=restored/row['path'];s=p.lstat()
        actual=dict(mode=stat.S_IMODE(s.st_mode),uid=s.st_uid,gid=s.st_gid,
                    mtime_ns=s.st_mtime_ns,birthtime_ns=birthtime(p),flags=s.st_flags)
        if row['kind']=='file':
            actual.update(size=s.st_size,sha256=digest(p))
            assert s.st_nlink==selected_links[(row['dev'],row['ino'])]
        for k,v in actual.items():
            if row[k]!=v: errors.append(dict(path=row['path'],field=k,expected=row[k],actual=v))
        assert ck(LIB.listxattr(os.fsencode(p),None,0,1))==0
        assert not subprocess.run(['/bin/ls','-lde',str(p)],check=True,capture_output=True,text=True).stdout.splitlines()[1:]
    expected={x['path'] for x in rows}
    found={str(p.relative_to(restored)) for p in restored.rglob('*')}
    assert found==expected,(found-expected,expected-found)
    proof=dict(status='pass' if not errors else 'failed',files=len(files),entries=len(rows),
               logical_bytes=sum(x['size'] for x in files),content_metadata_mismatches=errors,
               independent_original_inode_groups=len(groups),internal_hardlink_topology_equal=True,
               source_links_outside_selected_set=sum(max(0,x['nlink']-selected_links[(x['dev'],x['ino'])]) for x in files),
               unique_carrier_payloads=len(needed),carrier_sha256=identity['carrier']['sha256'])
    (dest/'verification.json').write_text(json.dumps(proof,indent=2)+'\n')
    assert not errors,errors
    print(json.dumps(proof,indent=2),flush=True)

if __name__=='__main__':
    main()
