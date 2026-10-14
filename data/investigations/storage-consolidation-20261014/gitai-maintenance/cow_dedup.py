#!/usr/bin/env python3
"""Bounded GitAI blob inventory and path-preserving APFS COW deduplication.

Only opaque payload hashes and filesystem metadata are inspected. No GitAI
checkpoint, prompt, transcript, rewrite log or external target is interpreted.
The apply operation requires the exact reviewed plan SHA-256 on its command line.
"""
from __future__ import annotations

import argparse
import ctypes
import datetime as dt
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import struct
import subprocess
import sys
import uuid

PROJECT = Path(__file__).resolve().parents[4]
EVIDENCE = Path(__file__).resolve().parent
AI = PROJECT / '.git/ai'
MIN_FREE = 10 * 1024**3
MAX_BLOBS = 100000
LIB = ctypes.CDLL('/usr/lib/libSystem.B.dylib', use_errno=True)
LIB.fclonefileat.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_char_p, ctypes.c_int]
LIB.fclonefileat.restype = ctypes.c_int
LIB.fcopyfile.argtypes = [ctypes.c_int, ctypes.c_int, ctypes.c_void_p, ctypes.c_uint32]
LIB.fcopyfile.restype = ctypes.c_int
LIB.acl_get_fd_np.argtypes = [ctypes.c_int, ctypes.c_int]
LIB.acl_get_fd_np.restype = ctypes.c_void_p
LIB.acl_to_text.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_ssize_t)]
LIB.acl_to_text.restype = ctypes.c_void_p
LIB.acl_free.argtypes = [ctypes.c_void_p]
LIB.acl_free.restype = ctypes.c_int
LIB.flistxattr.argtypes = [ctypes.c_int, ctypes.c_void_p, ctypes.c_size_t, ctypes.c_int]
LIB.flistxattr.restype = ctypes.c_ssize_t
LIB.fgetxattr.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_void_p,
                         ctypes.c_size_t, ctypes.c_uint32, ctypes.c_int]
LIB.fgetxattr.restype = ctypes.c_ssize_t
LIB.fsetxattr.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_void_p,
                         ctypes.c_size_t, ctypes.c_uint32, ctypes.c_int]
LIB.fsetxattr.restype = ctypes.c_int
LIB.renameatx_np.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int,
                            ctypes.c_char_p, ctypes.c_uint32]
LIB.renameatx_np.restype = ctypes.c_int


class AttrList(ctypes.Structure):
    _fields_ = [('bitmapcount', ctypes.c_ushort), ('reserved', ctypes.c_ushort),
                ('commonattr', ctypes.c_uint32), ('volattr', ctypes.c_uint32),
                ('dirattr', ctypes.c_uint32), ('fileattr', ctypes.c_uint32),
                ('forkattr', ctypes.c_uint32)]


LIB.fgetattrlist.argtypes = [ctypes.c_int, ctypes.POINTER(AttrList), ctypes.c_void_p,
                            ctypes.c_size_t, ctypes.c_ulong]
LIB.fgetattrlist.restype = ctypes.c_int
LIB.fsetattrlist.argtypes = LIB.fgetattrlist.argtypes
LIB.fsetattrlist.restype = ctypes.c_int


def birthtime_ns_fd(fd):
    attrs = AttrList(5, 0, 0x200, 0, 0, 0, 0)  # ATTR_CMN_CRTIME
    data = ctypes.create_string_buffer(20)  # u32 length + 4-byte-aligned timespec
    checked_call('fgetattrlist', fd, ctypes.byref(attrs), data, 20, 0)
    if struct.unpack_from('=I', data.raw)[0] != 20:
        raise RuntimeError('unexpected creation timestamp attribute length')
    seconds, nanos = struct.unpack_from('=qq', data.raw, 4)
    return seconds * 10**9 + nanos


def set_birthtime_ns_fd(fd, value):
    attrs = AttrList(5, 0, 0x200, 0, 0, 0, 0)
    data = ctypes.create_string_buffer(struct.pack('=qq', value // 10**9, value % 10**9), 16)
    return checked_call('fsetattrlist', fd, ctypes.byref(attrs), data, 16, 0)


def now():
    return dt.datetime.now(dt.timezone.utc).isoformat()


def free_bytes():
    s = os.statvfs(PROJECT)
    return s.f_bavail * s.f_frsize


def require_space():
    n = free_bytes()
    if n < MIN_FREE:
        raise RuntimeError(f'free space below 10 GiB: {n}')
    return n


def relative(p):
    return str(p.relative_to(PROJECT))


def regular_fd(p):
    p = Path(p)
    if not p.is_relative_to(PROJECT):
        raise RuntimeError('out-of-project path')
    for a in [p, *p.parents]:
        if a == PROJECT.parent:
            break
        s = a.lstat()
        if stat.S_ISLNK(s.st_mode):
            raise RuntimeError(f'symlink refused: {relative(a)}')
    fd = os.open(p, os.O_RDONLY | os.O_NOFOLLOW)
    s = os.fstat(fd)
    if not stat.S_ISREG(s.st_mode) or s.st_nlink != 1:
        os.close(fd)
        raise RuntimeError('non-regular or hardlinked file refused')
    return fd


def sha_fd(fd):
    os.lseek(fd, 0, os.SEEK_SET)
    h = hashlib.sha256()
    while b := os.read(fd, 1024 * 1024):
        h.update(b)
    return h.hexdigest()


def acl_sha(fd):
    acl = LIB.acl_get_fd_np(fd, 0x100)  # ACL_TYPE_EXTENDED, Darwin sys/acl.h
    if not acl:
        if ctypes.get_errno() == 2:  # ENOENT denotes no extended ACL.
            return None
        raise OSError(ctypes.get_errno(), 'acl_get_fd_np')
    length = ctypes.c_ssize_t()
    text = LIB.acl_to_text(acl, ctypes.byref(length))
    if not text:
        LIB.acl_free(acl)
        raise OSError(ctypes.get_errno(), 'acl_to_text')
    try:
        return hashlib.sha256(ctypes.string_at(text, length.value)).hexdigest()
    finally:
        LIB.acl_free(text)
        LIB.acl_free(acl)


def metadata_fd(fd):
    s = os.fstat(fd)
    size = LIB.flistxattr(fd, None, 0, 0)
    if size < 0:
        raise OSError(ctypes.get_errno(), 'flistxattr')
    names = ctypes.create_string_buffer(size)
    if LIB.flistxattr(fd, names, size, 0) != size:
        raise RuntimeError('extended attribute names changed')
    attrs = {}
    for name in sorted(n for n in names.raw.split(b'\0') if n):
        length = LIB.fgetxattr(fd, name, None, 0, 0, 0)
        if length < 0:
            raise OSError(ctypes.get_errno(), 'fgetxattr length')
        data = ctypes.create_string_buffer(length)
        if LIB.fgetxattr(fd, name, data, length, 0, 0) != length:
            raise RuntimeError('extended attribute changed')
        attrs[os.fsdecode(name)] = hashlib.sha256(data.raw).hexdigest()
    return {
        'dev': s.st_dev, 'inode': s.st_ino, 'mode': s.st_mode,
        'uid': s.st_uid, 'gid': s.st_gid, 'size': s.st_size,
        'nlink': s.st_nlink, 'flags': s.st_flags,
        'mtime_ns': s.st_mtime_ns, 'ctime_ns': s.st_ctime_ns,
        'atime_ns': s.st_atime_ns, 'birthtime': s.st_birthtime,
        'birthtime_ns': birthtime_ns_fd(fd),
        'blocks512': s.st_blocks, 'acl_sha256': acl_sha(fd),
        'xattr_sha256': attrs,
    }


def stable_identity(m):
    return {k: v for k, v in m.items()
            if k not in ('atime_ns', 'blocks512')}


def preserved_metadata(m):
    return {k: v for k, v in m.items()
            if k not in ('dev', 'inode', 'ctime_ns', 'blocks512')}


def snapshot(p):
    fd = regular_fd(p)
    try:
        before = metadata_fd(fd)
        digest = sha_fd(fd)
        after = metadata_fd(fd)
        if stable_identity(before) != stable_identity(after):
            raise RuntimeError(f'changed while hashing: {relative(p)}')
        if digest != p.name:
            raise RuntimeError(f'blob filename/hash mismatch: {relative(p)}')
        return {'path': relative(p), 'sha256': digest, 'metadata': after}
    finally:
        os.close(fd)


def checked_call(name, *args):
    result = getattr(LIB, name)(*args)
    if result:
        raise OSError(ctypes.get_errno(), name)
    return result


def clone_fd(source_fd, temp):
    parent_fd = os.open(temp.parent, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        return checked_call('fclonefileat', source_fd, parent_fd,
                            os.fsencode(temp.name), 4)  # CLONE_ACL
    finally:
        os.close(parent_fd)


def copy_target_metadata(target_fd, clone):
    fd = os.open(clone, os.O_RDONLY | os.O_NOFOLLOW)
    try:
        return copy_target_metadata_fd(target_fd, fd)
    finally:
        os.close(fd)


def copy_target_metadata_fd(target_fd, clone_fd):
    result = checked_call('fcopyfile', target_fd, clone_fd, None, 7)  # COPYFILE_METADATA
    set_birthtime_ns_fd(clone_fd, birthtime_ns_fd(target_fd))
    return result


def swap_paths(first, second):
    fds = [os.open(p.parent, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
           for p in (first, second)]
    try:
        result = checked_call('renameatx_np', fds[0], os.fsencode(first.name),
                              fds[1], os.fsencode(second.name), 2)  # RENAME_SWAP
        for fd in fds:
            os.fsync(fd)
        return result
    finally:
        for fd in fds:
            os.close(fd)


def durable_row(out, row):
    out.write(json.dumps(row, sort_keys=True) + '\n')
    out.flush()
    os.fsync(out.fileno())


def capability():
    folder = EVIDENCE / ('capability-fixture-' + uuid.uuid4().hex[:8])
    folder.mkdir()
    source, target, cloned = [folder / n for n in ('source', 'target', 'cloned')]
    if any(p.exists() for p in (source, target, cloned)):
        raise RuntimeError('capability fixture already exists')
    source.write_bytes(b'S' * 8192)
    target.write_bytes(b'S' * 8192)
    os.chmod(source, 0o600)
    os.chmod(target, 0o640)
    for p, value in ((source, b'source-metadata'), (target, b'target-metadata')):
        fd = regular_fd(p)
        try:
            checked_call('fsetxattr', fd, b'com.balloonspace.cow-test', value, len(value), 0, 0)
        finally:
            os.close(fd)
    subprocess.run(['/bin/chmod', '+a', 'everyone allow read', str(source)], check=True)
    subprocess.run(['/bin/chmod', '+a', 'everyone allow read,write', str(target)], check=True)
    os.utime(target, ns=(1710000000123456789, 1710000000123456789))
    os.chflags(target, 0x8000)  # UF_HIDDEN, synthetic local fixture only
    sf, tf = regular_fd(source), regular_fd(target)
    try:
        set_birthtime_ns_fd(sf, 1750000000123456789)
        set_birthtime_ns_fd(tf, 1600000000987654321)
        source_before = sha_fd(sf)
        target_before = metadata_fd(tf)
        clone_status = clone_fd(sf, cloned)
        metadata_status = copy_target_metadata(tf, cloned)
        cf = regular_fd(cloned)
        try:
            clone_before = metadata_fd(cf)
            clone_hash = sha_fd(cf)
        finally:
            os.close(cf)
        exact_metadata = preserved_metadata(target_before) == preserved_metadata(clone_before)
        with cloned.open('r+b') as f:
            f.write(b'C')
            f.flush()
            os.fsync(f.fileno())
        source_after = sha_fd(sf)
        clone_after = hashlib.sha256(cloned.read_bytes()).hexdigest()
        swap_return = swap_paths(target, cloned)
        swap_kept_original = cloned.lstat().st_ino == target_before['inode']
        swap_paths(target, cloned)  # Return synthetic fixture to its initial mapping.
        result = {'schema': 'balloonspace-gitai-cow-capability/v1', 'measured_utc': now(),
                  'fixture_directory': relative(folder),
                  'clone_return': clone_status, 'metadata_copy_return': metadata_status,
                  'source_sha_before': source_before, 'source_sha_after_clone_write': source_after,
                  'clone_sha_before_write': clone_hash, 'clone_sha_after_write': clone_after,
                  'source_unchanged_after_clone_write': source_before == source_after,
                  'clone_changed_after_own_write': clone_hash != clone_after,
                  'rename_swap_return': swap_return,
                  'rename_swap_retained_original_inode': swap_kept_original,
                  'distinct_inodes': target_before['inode'] != clone_before['inode'],
                  'exact_target_metadata_preserved': exact_metadata,
                  'target_before': target_before, 'clone_before': clone_before,
                  'free_bytes': free_bytes()}
        result['passed'] = all(result[k] for k in (
            'source_unchanged_after_clone_write', 'clone_changed_after_own_write',
            'distinct_inodes', 'exact_target_metadata_preserved',
            'rename_swap_retained_original_inode'))
        (EVIDENCE / 'capability.json').write_text(json.dumps(result, indent=2) + '\n')
        print(json.dumps({k: result[k] for k in ('passed', 'clone_return',
              'metadata_copy_return', 'exact_target_metadata_preserved')}))
        if not result['passed']:
            raise RuntimeError('capability proof failed')
    finally:
        os.close(sf)
        os.close(tf)


def plan():
    if not json.loads((EVIDENCE / 'capability.json').read_text())['passed']:
        raise RuntimeError('missing successful capability proof')
    free = require_space()
    admins = sorted(p.name for p in (PROJECT / '.git/worktrees').iterdir()
                    if p.is_dir() and not p.is_symlink())
    groups = {}
    excluded = 0
    candidates = 0
    marker_records = {}
    for namespace in sorted((AI / 'worktrees').iterdir()):
        if not namespace.is_dir() or namespace.is_symlink() or namespace.name in admins:
            continue
        logs = namespace / 'working_logs'
        if not logs.is_dir() or logs.is_symlink():
            continue
        for log in sorted(logs.iterdir()):
            marker = log / '.archived_at'
            blobs = log / 'blobs'
            if not log.is_dir() or log.is_symlink() or not marker.is_file() or marker.is_symlink():
                continue
            if not re.fullmatch('old-[0-9a-f]{40}', log.name):
                continue
            marker_fd = regular_fd(marker)
            try:
                marker_meta = metadata_fd(marker_fd)
                if marker_meta['size'] > 30:
                    raise RuntimeError('invalid archived marker size')
                marker_bytes = os.read(marker_fd, 30)
                if not re.fullmatch(rb'[0-9]{1,20}\s?', marker_bytes):
                    raise RuntimeError('invalid archived timestamp marker')
                archived_epoch = int(marker_bytes)
                if archived_epoch > dt.datetime.now(dt.timezone.utc).timestamp() - 86400:
                    continue
                marker_records[relative(marker)] = {'sha256': hashlib.sha256(marker_bytes).hexdigest(),
                                                    'metadata': metadata_fd(marker_fd),
                                                    'archived_epoch': archived_epoch}
            finally:
                os.close(marker_fd)
            if not blobs.is_dir() or blobs.is_symlink():
                continue
            for p in sorted(blobs.iterdir()):
                if not re.fullmatch('[0-9a-f]{64}', p.name):
                    excluded += 1
                    continue
                s = p.lstat()
                if not stat.S_ISREG(s.st_mode) or s.st_nlink != 1 or s.st_flags & ~0x8000:
                    excluded += 1
                    continue
                groups.setdefault(p.name, []).append(p)
                candidates += 1
                if candidates > MAX_BLOBS:
                    raise RuntimeError('metadata scan bound exceeded')
    records = []
    for digest, paths in sorted(groups.items()):
        if len(paths) < 2:
            continue
        copies = [snapshot(p) for p in paths]
        if len({c['metadata']['size'] for c in copies}) != 1:
            raise RuntimeError('same hash with different lengths')
        if len({c['metadata']['dev'] for c in copies}) != 1:
            raise RuntimeError('cross-volume group')
        records.append({'sha256': digest, 'source': copies[0], 'targets': copies[1:]})
        if len(records) % 500 == 0:
            print(json.dumps({'verified_groups': len(records)}), flush=True)
            require_space()
    result = {'schema': 'balloonspace-gitai-cow-plan/v1', 'created_utc': now(),
              'project_root': str(PROJECT), 'free_bytes_before': free,
              'registered_admin_ids_excluded': admins,
              'scope': 'archived log blobs in unregistered GitAI worktree namespaces',
              'candidate_paths': candidates, 'excluded_paths': excluded,
              'group_count': len(records),
              'target_count': sum(len(r['targets']) for r in records),
              'duplicate_logical_bytes': sum(t['metadata']['size'] for r in records for t in r['targets']),
              'archive_markers': marker_records,
              'groups': records}
    path = EVIDENCE / 'plan.json'
    path.write_text(json.dumps(result, indent=2, sort_keys=True) + '\n')
    digest = hashlib.sha256(path.read_bytes()).hexdigest()
    (EVIDENCE / 'plan.sha256').write_text(digest + '  plan.json\n')
    summary = {k: v for k, v in result.items() if k not in ('groups', 'archive_markers')}
    summary['validated_archive_markers'] = len(marker_records)
    summary['plan_sha256'] = digest
    (EVIDENCE / 'plan-summary.json').write_text(json.dumps(summary, indent=2) + '\n')
    print(json.dumps(summary))


def scoped_open_handles():
    # Only this project's exact GitAI tree is queried; no global process listing.
    r = subprocess.run(['/usr/sbin/lsof', '-nP', '+D', str(AI)],
                       capture_output=True, text=True, timeout=25)
    if r.returncode not in (0, 1):
        raise RuntimeError('scoped open-handle check failed')
    return {'measured_utc': now(), 'returncode': r.returncode,
            'stdout': r.stdout, 'stderr': r.stderr,
            'open_handle_rows': max(0, len(r.stdout.splitlines()) - 1)}


def apply(expected):
    path = EVIDENCE / 'plan.json'
    raw = path.read_bytes()
    digest = hashlib.sha256(raw).hexdigest()
    if digest != expected:
        raise RuntimeError('reviewed plan hash mismatch')
    p = json.loads(raw)
    if p['project_root'] != str(PROJECT):
        raise RuntimeError('project identity mismatch')
    current_admins = sorted(d.name for d in (PROJECT / '.git/worktrees').iterdir()
                            if d.is_dir() and not d.is_symlink())
    if current_admins != p['registered_admin_ids_excluded']:
        raise RuntimeError('worktree registration changed since reviewed plan')
    for name, expected_marker in p['archive_markers'].items():
        fd = regular_fd(PROJECT / name)
        try:
            if (stable_identity(metadata_fd(fd)) != stable_identity(expected_marker['metadata'])
                    or sha_fd(fd) != expected_marker['sha256']):
                raise RuntimeError('archive marker changed since reviewed plan')
        finally:
            os.close(fd)
    handles = scoped_open_handles()
    (EVIDENCE / 'scoped-open-handles-before.json').write_text(json.dumps(handles, indent=2) + '\n')
    if handles['open_handle_rows']:
        raise RuntimeError('GitAI open handles present; exact batch paused')
    free = require_space()
    journal = EVIDENCE / 'apply-journal.jsonl'
    if journal.exists():
        raise RuntimeError('journal already exists; do not replay without reconciliation')
    tempdir = EVIDENCE / 'clone-staging'
    tempdir.mkdir(exist_ok=True)
    completed = 0
    with journal.open('x') as out:
        for group in p['groups']:
            source = group['source']
            source_path = PROJECT / source['path']
            source_fd = regular_fd(source_path)
            try:
                source_before = metadata_fd(source_fd)
                if stable_identity(source_before) != stable_identity(source['metadata']):
                    raise RuntimeError('canonical source changed since plan')
                if sha_fd(source_fd) != group['sha256']:
                    raise RuntimeError('source hash changed since plan')
                for target in group['targets']:
                    target_path = PROJECT / target['path']
                    target_fd = regular_fd(target_path)
                    temp = tempdir / ('clone-' + uuid.uuid4().hex)
                    swapped = False
                    try:
                        before = metadata_fd(target_fd)
                        if stable_identity(before) != stable_identity(target['metadata']):
                            raise RuntimeError('target changed since plan')
                        if sha_fd(target_fd) != group['sha256']:
                            raise RuntimeError('target hash changed since plan')
                        before = metadata_fd(target_fd)
                        if before['dev'] != os.stat(tempdir).st_dev:
                            raise RuntimeError('staging is on another volume')
                        clone_return = clone_fd(source_fd, temp)
                        metadata_return = copy_target_metadata(target_fd, temp)
                        clone_fd_value = regular_fd(temp)
                        try:
                            clone_metadata = metadata_fd(clone_fd_value)
                            if sha_fd(clone_fd_value) != group['sha256']:
                                raise RuntimeError('clone content mismatch')
                            # Hash reads may affect atime; reapply target metadata last.
                            copy_target_metadata_fd(target_fd, clone_fd_value)
                            clone_metadata = metadata_fd(clone_fd_value)
                            if preserved_metadata(clone_metadata) != preserved_metadata(before):
                                raise RuntimeError('clone target metadata mismatch')
                            os.fsync(clone_fd_value)
                        finally:
                            os.close(clone_fd_value)
                        if stable_identity(metadata_fd(target_fd)) != stable_identity(before):
                            raise RuntimeError('target changed before atomic replacement')
                        s = target_path.lstat()
                        if (s.st_dev, s.st_ino, s.st_size, s.st_mtime_ns, s.st_ctime_ns) != tuple(
                                before[k] for k in ('dev', 'inode', 'size', 'mtime_ns', 'ctime_ns')):
                            raise RuntimeError('target path changed before atomic replacement')
                        if stable_identity(metadata_fd(source_fd)) != stable_identity(source_before):
                            raise RuntimeError('canonical source changed before replacement')
                        durable_row(out, {'status': 'intent', 'recorded_utc': now(),
                                          'source': source['path'], 'target': target['path'],
                                          'original_staging_path': relative(temp),
                                          'sha256_before': group['sha256'], 'before': before,
                                          'clone_return': clone_return,
                                          'metadata_copy_return': metadata_return})
                        swap_return = swap_paths(temp, target_path)
                        swapped = True
                        old_metadata = metadata_fd(target_fd)
                        original_same = temp.lstat().st_ino == before['inode']
                        if (not original_same or sha_fd(target_fd) != group['sha256']
                                or preserved_metadata(old_metadata) != preserved_metadata(before)):
                            swap_paths(temp, target_path)
                            swapped = False
                            durable_row(out, {'status': 'rolled_back', 'target': target['path'],
                                              'original_staging_path': relative(temp),
                                              'reason': 'post-swap original CAS mismatch'})
                            raise RuntimeError('original target changed during atomic exchange; rolled back')
                        after_fd = regular_fd(target_path)
                        try:
                            after_hash = sha_fd(after_fd)
                            copy_target_metadata_fd(target_fd, after_fd)
                            after = metadata_fd(after_fd)
                            if after_hash != group['sha256'] or preserved_metadata(after) != preserved_metadata(before):
                                raise RuntimeError('post-replacement verification mismatch')
                            os.fsync(after_fd)
                        finally:
                            os.close(after_fd)
                        row = {'status': 'complete', 'completed_utc': now(), 'source': source['path'],
                               'target': target['path'], 'sha256_before': group['sha256'],
                               'sha256_after': after_hash, 'before': before, 'after': after,
                               'original_staging_path': relative(temp),
                               'original_staging_sha256': sha_fd(target_fd),
                               'clone_return': clone_return, 'metadata_copy_return': metadata_return,
                               'rename_swap_return': swap_return}
                        durable_row(out, row)
                        temp.unlink()  # Original duplicate bytes represented and verified at both live paths.
                        dir_fd = os.open(tempdir, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
                        try:
                            os.fsync(dir_fd)
                        finally:
                            os.close(dir_fd)
                        durable_row(out, {'status': 'redundant_original_retired',
                                          'target': target['path'],
                                          'original_staging_path': relative(temp)})
                        completed += 1
                        if completed % 250 == 0:
                            print(json.dumps({'completed_targets': completed}), flush=True)
                            require_space()
                    finally:
                        os.close(target_fd)
                        if temp.exists() and not swapped:
                            temp.unlink()  # Only this process's verified temporary clone.
            finally:
                os.close(source_fd)
    result = {'schema': 'balloonspace-gitai-cow-apply/v1', 'completed_utc': now(),
              'plan_sha256': digest, 'completed_targets': completed,
              'duplicate_logical_bytes': p['duplicate_logical_bytes'],
              'free_bytes_before': free, 'free_bytes_after': free_bytes(),
              'physical_savings_attribution': 'unknown: APFS extents/snapshots and parallel user activity',
              'all_paths_preserved': completed == p['target_count'],
              'controls_or_main_git_objects_modified': False}
    (EVIDENCE / 'apply-summary.json').write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result))


def reconcile():
    """Report interruption state. Never replace or delete a preserved original."""
    journal = EVIDENCE / 'apply-journal.jsonl'
    rows = [json.loads(line) for line in journal.read_text().splitlines() if line]
    latest = {}
    for row in rows:
        latest[row['target']] = row
    unresolved = []
    for target, row in latest.items():
        if row['status'] == 'redundant_original_retired':
            continue
        entry = {'target': target, 'last_status': row['status']}
        for role, name in [('target', target), ('staging', row['original_staging_path'])]:
            q = PROJECT / name
            if q.exists():
                fd = regular_fd(q)
                try:
                    entry[role + '_sha256'] = sha_fd(fd)
                    entry[role + '_metadata'] = metadata_fd(fd)
                finally:
                    os.close(fd)
            else:
                entry[role + '_exists'] = False
        unresolved.append(entry)
    result = {'measured_utc': now(), 'unresolved_count': len(unresolved), 'unresolved': unresolved}
    (EVIDENCE / 'interruption-reconciliation.json').write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps({'unresolved_count': len(unresolved)}))


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('operation', choices=('capability', 'plan', 'apply', 'reconcile'))
    parser.add_argument('--approved-plan-sha256')
    a = parser.parse_args()
    if a.operation == 'capability':
        capability()
    elif a.operation == 'plan':
        plan()
    elif a.operation == 'reconcile':
        reconcile()
    else:
        if not a.approved_plan_sha256:
            parser.error('apply requires --approved-plan-sha256')
        apply(a.approved_plan_sha256)


if __name__ == '__main__':
    main()
