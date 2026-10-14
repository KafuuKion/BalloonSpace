#!/usr/bin/env python3
"""DRAFT: preserve one pinned historical GitAI batch and actually restore it.

No source mutation, GitAI command, GC, retirement, or implicit destination exists.
Capture needs the coordinator's explicit admission. Restore reads a frozen packet
only. This draft has received static review; it has not been executed.
"""
from __future__ import annotations

import argparse
from collections import Counter
import copy
import ctypes
from datetime import datetime, timezone
import fcntl
import gzip
import hashlib
import io
import json
import lzma
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tarfile
import types

sys.dont_write_bytecode = True
PROJECT = Path('~/Documents/Dev/BalloonSpace')
ARCHIVES = PROJECT / 'data/archives/gitai-current-preservation-20261014'
PLAN = PROJECT / ('data/investigations/storage-consolidation-20261014/'
                  'worktree-lifecycle/next-gitai-liveness/cold-candidate-batches.json')
PLAN_SHA256 = '7c7577ab8fbe0bc1867608d234602b5d6e61c821acea3de45fc429eb6fb0baf9'
RECIPE_SHA256 = {
    'capture_source_metadata.py': '2e13b04d6712c61ae320626d53045fc74198e9e243596a78ca7fe61982d98d95',
    'apply_source_metadata.py': 'dbfdaf56091d55c7b23e4ef0dc84687bd69e4ac6321dee6c6c399735d2c024db',
    'restore_metadata.py': '534976c6006bfd9eac3cf64880e83939663e6c1cfb225cd817927c6d366fa0eb',
}
FLOOR = 5905580032  # Current user phase: 5 GiB plus 512 MiB, not old 10 GiB default.
BUF = 1024 * 1024
DIR_FLAGS = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC
FILE_FLAGS = os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC
NEW_FLAGS = os.O_RDWR | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC
OID = re.compile(r'[0-9a-f]{40}')
LOG = re.compile(r'(?:old-)?[0-9a-f]{40}')
BLOB = re.compile(r'[0-9a-f]{64}')
CONTROLS = {'INITIAL', 'CARRYOVER_CHECKPOINTS.jsonl', 'checkpoints.jsonl',
            '.committed_as', '.archived_at'}
EXCLUDED = '.git/ai/working_logs/74262c55adc76cdf6784121e9a0f834c40e51fee'
SCHEMA = 'balloonspace-gitai-historical-batch/v1'
PINNED_PROTECTED = [
    '.git/ai/working_logs/old-9f522118d112e7e8c8a06929be09fa0f0227ae3e',
    '.git/ai/worktrees/BalloonSpace1/working_logs/old-25194b56187da64d278822f9ee1eaa534db09014',
    '.git/ai/worktrees/BalloonSpace3/working_logs/54dc3587914eb44700b18d8eed6c373c5f2307f4',
    '.git/ai/worktrees/BalloonSpace4/working_logs/e9a6fbc7f6b36b8000525e826197a1bd56e879d4',
    '.git/ai/worktrees/BalloonSpace4/working_logs/old-8c08d0eac4386e18d275c486229f72d4c051cb71',
    '.git/ai/worktrees/BalloonSpace5/working_logs/old-8b924bec58a4389c9edfa8d61f2deb7f0c79ce29',
    '.git/ai/worktrees/BalloonSpace6/working_logs/old-42fb2b0f98d4205419b01b1ad6f4dfe957bccd8a',
]


class GateError(RuntimeError):
    """Fixed, nonsecret diagnostic; raw body/metadata values are never printed."""


def require(ok, message):
    if not ok:
        raise GateError(message)


def utc():
    return datetime.now(timezone.utc).isoformat()


def encoded(value):
    return json.dumps(value, sort_keys=True, ensure_ascii=True,
                      separators=(',', ':')).encode('utf-8') + b'\n'


def digest(data):
    return hashlib.sha256(data).hexdigest()


def components(rel):
    parts = rel.split('/')
    require(bool(parts) and all(p not in {'', '.', '..'} for p in parts)
            and '\\' not in rel and '\x00' not in rel, 'Unsafe literal relative path.')
    return parts


def absolute_literal(path):
    p = Path(path)
    require(p.is_absolute() and str(p) == path and '..' not in p.parts,
            'An exact absolute literal path is required.')
    return p


def open_dir(path):
    """Open every absolute ancestor with O_DIRECTORY|O_NOFOLLOW."""
    p = absolute_literal(str(path))
    fd = os.open('/', DIR_FLAGS)
    try:
        for part in p.parts[1:]:
            nxt = os.open(part, DIR_FLAGS, dir_fd=fd)
            os.close(fd)
            fd = nxt
        return fd
    except BaseException:
        os.close(fd)
        raise


def parent_at(rootfd, rel):
    parts = components(rel)
    fd = os.dup(rootfd)
    try:
        for part in parts[:-1]:
            nxt = os.open(part, DIR_FLAGS, dir_fd=fd)
            os.close(fd)
            fd = nxt
        return fd, parts[-1]
    except BaseException:
        os.close(fd)
        raise


def open_at(rootfd, rel, directory=False, create=False):
    pfd, name = parent_at(rootfd, rel)
    try:
        flags = NEW_FLAGS if create else DIR_FLAGS if directory else FILE_FLAGS
        return os.open(name, flags, 0o600, dir_fd=pfd)
    finally:
        os.close(pfd)


def stat_signature(s):
    return (s.st_dev, s.st_ino, s.st_mode, s.st_uid, s.st_gid, s.st_size,
            s.st_nlink, getattr(s, 'st_flags', 0), s.st_mtime_ns, s.st_ctime_ns,
            getattr(s, 'st_blocks', 0))  # atime alone changes from ordinary reads.


def read_exact_file(path, limit):
    """Read a reviewed control/program/archive-packet file, never a payload."""
    p = absolute_literal(str(path))
    pfd = open_dir(p.parent)
    fd = None
    try:
        before = os.stat(p.name, dir_fd=pfd, follow_symlinks=False)
        require(stat.S_ISREG(before.st_mode) and before.st_nlink == 1
                and before.st_size <= limit, 'Control file type/size/link gate failed.')
        fd = os.open(p.name, FILE_FLAGS, dir_fd=pfd)
        require(stat_signature(os.fstat(fd)) == stat_signature(before),
                'Control pathname/FD identity changed.')
        blocks = []
        while True:
            b = os.read(fd, min(BUF, limit + 1))
            if not b:
                break
            blocks.append(b)
            require(sum(map(len, blocks)) <= limit, 'Control file exceeded its bound.')
        after = os.stat(p.name, dir_fd=pfd, follow_symlinks=False)
        require(stat_signature(after) == stat_signature(before)
                == stat_signature(os.fstat(fd)), 'Control file changed during read.')
        return b''.join(blocks)
    finally:
        if fd is not None:
            os.close(fd)
        os.close(pfd)


def free_bytes(fd):
    s = os.fstatvfs(fd)
    return s.f_bavail * s.f_frsize


def guard(fd, remaining=0, concurrent=0):
    require(concurrent >= 0 and remaining >= 0, 'Negative allocation reservation.')
    require(free_bytes(fd) >= FLOOR + remaining + concurrent,
            'Current 5.5 GiB reserve plus remaining/concurrent allocation unavailable.')


def write_new(dfd, name, data):
    components(name)
    require('/' not in name, 'Packet file must be an immediate leaf.')
    fd = os.open(name, NEW_FLAGS, 0o600, dir_fd=dfd)
    try:
        view = memoryview(data)
        while view:
            n = os.write(fd, view)
            require(n > 0, 'Short packet write.')
            view = view[n:]
        os.fchmod(fd, 0o400)
        os.fsync(fd)
    finally:
        os.close(fd)
    os.fsync(dfd)


def new_data_directory(destination):
    p = absolute_literal(destination)
    require(p.is_relative_to(PROJECT / 'data') and p != PROJECT / 'data',
            'Destination must be NEW and inside this project data directory.')
    pfd = open_dir(p.parent)  # Parent must already exist; no implicit mkdir tree.
    try:
        os.mkdir(p.name, 0o700, dir_fd=pfd)  # Exclusive, including dangling links.
        fd = os.open(p.name, DIR_FLAGS, dir_fd=pfd)
        require(stat_signature(os.stat(p.name, dir_fd=pfd, follow_symlinks=False))
                == stat_signature(os.fstat(fd)), 'New destination identity changed.')
        os.fsync(pfd)
        return p, fd
    finally:
        os.close(pfd)


def load_recipes(recipe_bytes, directory):
    """Execute only the SHA-pinned program bytes, never their fixture/main paths."""
    loaded = []
    for name, module_name in [('capture_source_metadata.py', 'capture_source_metadata'),
                              ('apply_source_metadata.py', 'apply_source_metadata'),
                              ('restore_metadata.py', 'restore_metadata')]:
        b = recipe_bytes[name]
        require(digest(b) == RECIPE_SHA256[name], 'Reviewed recipe SHA changed.')
        module = types.ModuleType(module_name)
        module.__file__ = str(directory / name)
        sys.modules[module_name] = module
        exec(compile(b, module.__file__, 'exec'), module.__dict__)
        loaded.append(module)
    return tuple(loaded)


def source_norm(row, apply):
    m = row.get('lstat_after') or row.get('after') or row
    n = apply._normalize_for_compare(row)
    n.pop('atime_ns', None)
    n.update({k: m[k] for k in ['device', 'inode', 'type', 'size_bytes',
                                'nlink', 'ctime_ns', 'blocks512']})
    return n


def metadata_stat(row):
    return row.get('lstat_after') or row.get('after') or row


def capture_entry(rootfd, rel, cap):
    """Full FD metadata plus fresh no-follow leaf stats before AND after capture."""
    pfd, name = parent_at(rootfd, rel)
    fd = None
    try:
        before = os.stat(name, dir_fd=pfd, follow_symlinks=False)
        require(stat.S_ISDIR(before.st_mode) or stat.S_ISREG(before.st_mode),
                'Unexpected source object type; original remains intact.')
        fd = os.open(name, DIR_FLAGS if stat.S_ISDIR(before.st_mode) else FILE_FLAGS,
                     dir_fd=pfd)
        require(stat_signature(before) == stat_signature(os.fstat(fd)),
                'Source leaf differs from the opened no-follow FD.')
        row = cap.capture_fd(fd)
        after = os.stat(name, dir_fd=pfd, follow_symlinks=False)
        require(stat_signature(before) == stat_signature(after)
                == stat_signature(os.fstat(fd)), 'Source leaf changed during metadata capture.')
        # Keep every observed stat/Mac value once after proving all three stats
        # equal. Duplicating before/after stamps would consume the pinned budget.
        return {**cap.stamp(after), 'birthtime_ns_exact': row['birthtime_ns_exact'],
                'acl': row['acl'], 'xattrs': row['xattrs'],
                'fd_and_fresh_path_stats_equal': True}
    finally:
        if fd is not None:
            os.close(fd)
        os.close(pfd)


def allowed_unit(unit, active_admins):
    p = components(unit['path'])
    require(p[:2] == ['.git', 'ai'] and unit['path'] != EXCLUDED,
            'Only exact reviewed project GitAI sources are accepted.')
    kind = unit['unit_kind']
    if kind in {'whole_inactive_admin_namespace', 'whole_inactive_empty_log_admin_namespace'}:
        return len(p) == 4 and p[2] == 'worktrees' and p[3] not in active_admins
    if kind == 'single_historical_working_log':
        return ((len(p) == 4 and p[2] == 'working_logs' and LOG.fullmatch(p[3]))
                or (len(p) == 6 and p[2] == 'worktrees' and p[4] == 'working_logs'
                    and LOG.fullmatch(p[5]) and p[5].startswith('old-')))
    return False


def allowed_entry(unit, local, kind):
    """Known directory/control/blob names only; bodies remain uninterpreted."""
    if local == '.':
        return kind == 'directory'
    parts = components(local)
    whole = unit['unit_kind'].startswith('whole_inactive_')
    if whole:
        if local == 'logs':
            return kind == 'directory'  # Empty legacy value; every child is rejected below.
        if local == 'rewrite_log':
            return kind == 'regular_file'
        if parts[0] != 'working_logs':
            return False
        if len(parts) == 1:
            return kind == 'directory'
        if not LOG.fullmatch(parts[1]):
            return False
        if len(parts) == 2:
            return kind == 'directory'
        parts = parts[2:]
    if parts == ['blobs']:
        return kind == 'directory'
    if len(parts) == 2 and parts[0] == 'blobs' and BLOB.fullmatch(parts[1]):
        return kind == 'regular_file'
    return len(parts) == 1 and parts[0] in CONTROLS and kind == 'regular_file'


def collect_unit(rootfd, unit, cap):
    entries = {}
    ordered_descendants = []  # Exact classifier os.walk order: dirs, files, recurse.

    def visit(local):
        rel = unit['path'] + ('' if local == '.' else '/' + local)
        row = capture_entry(rootfd, rel, cap)
        require(allowed_entry(unit, local, row['type']) and not cap.protected(rel),
                'Unknown/protected source path schema requires a new review.')
        require(row['uid'] == 504 and row['gid'] == 20,
                'Source ownership differs from the reviewed UID504/GID20 set.')
        if row['type'] == 'regular_file':
            require(row['nlink'] == 1, 'Unreviewed source hardlink group remains in place.')
        entries[rel] = {'unit_path': unit['path'], 'local_path': local, 'metadata': row}
        if row['type'] != 'directory':
            return
        dfd = open_at(rootfd, rel, directory=True)
        try:
            names = sorted(os.listdir(dfd))
            ds, fs = [], []
            for name in names:
                require(name not in {'', '.', '..'} and '/' not in name,
                        'Invalid source child name.')
                s = os.stat(name, dir_fd=dfd, follow_symlinks=False)
                (ds if stat.S_ISDIR(s.st_mode) else fs).append(name)
            for name in ds + fs:
                child = name if local == '.' else local + '/' + name
                s = os.stat(name, dir_fd=dfd, follow_symlinks=False)
                ordered_descendants.append((child, s))
            for name in fs:
                visit(name if local == '.' else local + '/' + name)
            for name in ds:
                visit(name if local == '.' else local + '/' + name)
        finally:
            os.close(dfd)

    visit('.')
    h = hashlib.sha256()
    counts, roles = Counter(), Counter()
    logical = allocated = 0
    for local, observed in ordered_descendants:
        rel = unit['path'] + '/' + local
        m = metadata_stat(entries[rel]['metadata'])
        require(stat_signature(observed) == stat_signature_from_metadata(m),
                'Source child changed between listing and FD metadata capture.')
        k = 'directory' if m['type'] == 'directory' else 'regular'
        lite = {'path': local, 'kind': k, 'size': m['size_bytes'],
                'allocated_bytes': m['blocks512'] * 512, 'device': m['device'],
                'inode': m['inode'], 'mode': oct(m['mode']), 'mtime_ns': m['mtime_ns'],
                'ctime_ns': m['ctime_ns']}
        h.update(json.dumps(lite, sort_keys=True).encode() + b'\n')
        counts[k] += 1
        if k == 'regular':
            logical += m['size_bytes']
            allocated += m['blocks512'] * 512
            roles['blob_payload' if local.split('/')[-2:-1] == ['blobs']
                  else local.split('/')[-1]] += 1
    pinned = unit['metadata']
    require(h.hexdigest() == pinned['metadata_signature']
            and dict(counts) == pinned['entry_counts']
            and dict(roles) == pinned['role_counts']
            and logical == pinned['logical_bytes'] and allocated == pinned['allocated_bytes'],
            'Exact source metadata/path/count/byte pin differs from the accepted plan.')
    return entries


def stat_signature_from_metadata(m):
    return (m['device'], m['inode'], m['mode_with_type'], m['uid'], m['gid'],
            m['size_bytes'], m['nlink'], m['flags'], m['mtime_ns'], m['ctime_ns'],
            m['blocks512'])


def verify_frozen_source_plan(entries, batch):
    """Recompute the exact accepted metadata digest using frozen records only."""
    for unit in batch['units']:
        rows = {r['local_path']: r for r in entries.values() if r['unit_path'] == unit['path']}
        require('.' in rows and rows['.']['metadata']['type'] == 'directory',
                'Frozen source unit root/empty directory is missing.')
        h = hashlib.sha256()
        counts, roles = Counter(), Counter()
        logical = allocated = 0
        visited = {'.'}

        def visit(local):
            nonlocal logical, allocated
            children = [p for p in rows if p != '.' and str(Path(p).parent) == local]
            ds = sorted(p for p in children if rows[p]['metadata']['type'] == 'directory')
            fs = sorted(p for p in children if rows[p]['metadata']['type'] == 'regular_file')
            require(len(children) == len(ds) + len(fs), 'Frozen source has an unsupported object type.')
            for p in ds + fs:
                visited.add(p)
                m = metadata_stat(rows[p]['metadata'])
                k = 'directory' if m['type'] == 'directory' else 'regular'
                lite = {'path': p, 'kind': k, 'size': m['size_bytes'],
                        'allocated_bytes': m['blocks512'] * 512, 'device': m['device'],
                        'inode': m['inode'], 'mode': oct(m['mode']), 'mtime_ns': m['mtime_ns'],
                        'ctime_ns': m['ctime_ns']}
                h.update(json.dumps(lite, sort_keys=True).encode() + b'\n')
                counts[k] += 1
                if k == 'regular':
                    logical += m['size_bytes']
                    allocated += m['blocks512'] * 512
                    roles['blob_payload' if p.split('/')[-2:-1] == ['blobs']
                          else p.split('/')[-1]] += 1
            for p in ds:
                visit(p)

        visit('.')
        pinned = unit['metadata']
        require(visited == set(rows) and h.hexdigest() == pinned['metadata_signature']
                and dict(counts) == pinned['entry_counts'] and dict(roles) == pinned['role_counts']
                and logical == pinned['logical_bytes'] and allocated == pinned['allocated_bytes'],
                'Frozen original metadata/path/count/byte contract differs from the pinned plan.')


def native_heads(expected):
    """Scoped native reads only; ignore personal/system Git configuration."""
    env = {k: v for k, v in os.environ.items() if not k.startswith('GIT_')}
    env.update(GIT_CONFIG_NOSYSTEM='1', GIT_CONFIG_GLOBAL='/dev/null',
               GIT_OPTIONAL_LOCKS='0', GIT_TERMINAL_PROMPT='0')

    def git(args):
        r = subprocess.run(['/usr/bin/git', '--no-optional-locks', '-c',
                            'core.hooksPath=/dev/null', '-c', 'gc.auto=0', '-c',
                            'maintenance.auto=false', '-C', str(PROJECT), *args],
                           env=env, capture_output=True, timeout=30)
        require(r.returncode == 0 and not r.stderr, 'Scoped native HEAD/admin read failed.')
        return r.stdout

    records = []
    for block in git(['worktree', 'list', '--porcelain', '-z']).split(b'\0\0'):
        fields = {}
        for field in block.split(b'\0'):
            k, _, v = field.partition(b' ')
            fields[k.decode('ascii', 'strict')] = v.decode('utf-8', 'strict')
        if 'worktree' not in fields:
            continue
        p = Path(fields['worktree'])
        if not p.is_dir():
            continue
        require('prunable' not in fields, 'Existing native worktree is prunable/ambiguous.')
        actual = git(['-C', str(p), 'rev-parse', 'HEAD']).decode().strip()
        admin = Path(git(['-C', str(p), 'rev-parse', '--absolute-git-dir']).decode().strip())
        if p == PROJECT:
            require(admin == PROJECT / '.git', 'Main native admin identity differs.')
            aid = 'main'
        else:
            require(admin.parent == PROJECT / '.git/worktrees',
                    'Native worktree admin is outside the exact project registry.')
            aid = admin.name
        require(actual == fields.get('HEAD') and OID.fullmatch(actual),
                'Fresh native and registry HEAD disagree.')
        records.append({'path': str(p), 'head': actual, 'admin_id': aid})
    wanted = [
        {'path': h['path'], 'head': h['head'], 'admin_id': h['admin_id']}
        for h in expected if h['native_readable']]
    key = lambda h: (h['path'], h['head'], h['admin_id'])
    expected_admins = {(h['path'], h['admin_id']) for h in wanted}
    require({(h['path'], h['admin_id']) for h in records} == expected_admins,
            'Existing native worktree path/admin set changed; coordinator must repin.')
    require(sorted((h for h in records if h['admin_id'] != 'main'), key=key)
            == sorted((h for h in wanted if h['admin_id'] != 'main'), key=key),
            'A managed owner HEAD changed; coordinator must reclassify its contexts.')
    return {'utc': utc(), 'current_heads': sorted(records, key=key),
            'main_HEAD_may_advance_if_all_selected_base_and_marker_contexts_remain_disjoint': True,
            'lifecycle_raw_sha_not_an_admission_predicate': True}


def no_handles(units):
    # One project-scoped traversal avoids hundreds of redundant lsof subprocesses.
    r = subprocess.run(['/usr/sbin/lsof', '-nP', '-Fpcafn', '+D',
                        str(PROJECT / '.git/ai')], capture_output=True, timeout=60)
    require(r.returncode in {0, 1} and not r.stderr,
            'Unreliable project-scoped lsof observation blocks capture.')
    selected = [str(PROJECT / u['path']) for u in units]
    matching = []
    unselected = 0
    for line in r.stdout.decode('utf-8', 'strict').splitlines():
        if not line.startswith('n'):
            continue
        name = line[1:]
        if any(name == p or name.startswith(p + '/') for p in selected):
            matching.append(name)
        else:
            unselected += 1
    require(not matching, 'A selected source handle blocks capture, including read-only handles.')
    require(not r.stdout or unselected > 0,
            'Unparsed project-scoped lsof output requires owner review.')
    return {'utc': utc(), 'project_scope': '.git/ai', 'exit_code': r.returncode,
            'exact_selected_paths': [u['path'] for u in units],
            'selected_handle_count': 0, 'unselected_handle_count': unselected,
            'any_selected_handle_blocks': True,
            'global_queue_state': 'unknown; never inspected or claimed clear'}


def protected_contexts(rootfd, heads, cap, apply):
    """Only names/metadata and exact 40-hex committed markers, no JSON/body parsing."""
    active = {h['admin_id']: h['head'] for h in heads['current_heads']}
    roots = [('main', '.git/ai/working_logs')]
    wfd = open_at(rootfd, '.git/ai/worktrees', directory=True)
    try:
        for admin in sorted(os.listdir(wfd)):
            s = os.stat(admin, dir_fd=wfd, follow_symlinks=False)
            if admin == '.DS_Store' and stat.S_ISREG(s.st_mode):
                continue  # Known Finder metadata remains untouched as a shared root control.
            require(stat.S_ISDIR(s.st_mode), 'Unknown GitAI admin topology requires review.')
            afd = os.open(admin, DIR_FLAGS, dir_fd=wfd)
            try:
                try:
                    s = os.stat('working_logs', dir_fd=afd, follow_symlinks=False)
                except FileNotFoundError:
                    continue
                require(stat.S_ISDIR(s.st_mode), 'Unknown working-log topology requires review.')
                roots.append((admin, '.git/ai/worktrees/' + admin + '/working_logs'))
            finally:
                os.close(afd)
    finally:
        os.close(wfd)
    protected = set(PINNED_PROTECTED)
    markers = []
    for admin, logs in roots:
        lfd = open_at(rootfd, logs, directory=True)
        try:
            for name in sorted(os.listdir(lfd)):
                require(LOG.fullmatch(name), 'Unreviewed working-log namespace name.')
                s = os.stat(name, dir_fd=lfd, follow_symlinks=False)
                require(stat.S_ISDIR(s.st_mode), 'Working-log namespace is not a literal directory.')
                rel = logs + '/' + name
                if admin in active and name.removeprefix('old-') == active[admin]:
                    protected.add(rel)
                nfd = os.open(name, DIR_FLAGS, dir_fd=lfd)
                try:
                    try:
                        s = os.stat('.committed_as', dir_fd=nfd, follow_symlinks=False)
                    except FileNotFoundError:
                        continue
                    require(stat.S_ISREG(s.st_mode) and s.st_size == 40 and s.st_nlink == 1,
                            'Committed-marker schema changed; exact consumer review required.')
                    mrel = rel + '/.committed_as'
                    row = capture_entry(rootfd, mrel, cap)  # Full metadata BEFORE marker read.
                    mfd = os.open('.committed_as', FILE_FLAGS, dir_fd=nfd)
                    try:
                        require(source_norm(cap.capture_fd(mfd), apply) == source_norm(row, apply),
                                'Marker FD differs from its captured metadata.')
                        b = os.read(mfd, 41)
                        require(re.fullmatch(rb'[0-9a-f]{40}', b),
                                'Committed marker is not exact nonsecret 40-hex.')
                        require(source_norm(cap.capture_fd(mfd), apply) == source_norm(row, apply)
                                and stat_signature(os.stat('.committed_as', dir_fd=nfd,
                                                           follow_symlinks=False))
                                == stat_signature_from_metadata(metadata_stat(row)),
                                'Committed marker changed during its bounded read.')
                    finally:
                        os.close(mfd)
                    oid = b.decode('ascii')
                    markers.append({'path': mrel, 'oid': oid})
                    if admin in active and oid == active[admin]:
                        protected.add(rel)
                finally:
                    os.close(nfd)
        finally:
            os.close(lfd)
    lockfd = open_at(rootfd, '.git/ai/locks', directory=True)
    lock_controls = {}
    try:
        for name in sorted(os.listdir(lockfd)):
            require('/' not in name and name not in {'', '.', '..'}, 'Invalid lock control name.')
            s = os.stat(name, dir_fd=lockfd, follow_symlinks=False)
            require(stat.S_ISREG(s.st_mode) and s.st_size == 0 and s.st_nlink == 1,
                    'Nonempty/special/shared project lock requires exact owner resolution.')
            row = capture_entry(rootfd, '.git/ai/locks/' + name, cap)
            lock_controls[name] = source_norm(row, apply)
    finally:
        os.close(lockfd)
    lock_guard = subprocess.run(['/usr/sbin/lsof', '-nP', '-Fpcafn', '+D',
                                 str(PROJECT / '.git/ai/locks')], capture_output=True, text=True)
    require(lock_guard.returncode == 1 and not lock_guard.stdout and not lock_guard.stderr,
            'Project lock open handle or failed inspection blocks capture.')
    return {'utc': utc(), 'protected_log_paths': sorted(protected),
            'marker_ids': sorted(markers, key=lambda m: m['path']),
            'persistent_zero_byte_lock_controls': lock_controls,
            'lock_directory_zero_handles': {'exit': lock_guard.returncode,
                'stdout': lock_guard.stdout, 'stderr': lock_guard.stderr},
            'global_queue_state': 'unknown'}


def reject_overlap(units, protected):
    paths = [u['path'] for u in units]
    for i, p in enumerate(paths):
        require(not any(p == q or p.startswith(q + '/') or q.startswith(p + '/')
                        for q in paths[i + 1:]), 'Candidate units overlap.')
        require(not any(p == q or p.startswith(q + '/') or q.startswith(p + '/')
                        for q in list(protected) + PINNED_PROTECTED + [EXCLUDED]),
                'Candidate overlaps a protected context.')


def scaffold_paths(entries):
    parents = set()
    for rel in entries:
        p = Path(rel).parent
        while str(p) != '.':
            parents.add(str(p))
            p = p.parent
    return sorted(parents - set(entries), key=lambda p: (p.count('/'), p))


def tar_info(name, size=0, directory=False):
    i = tarfile.TarInfo(name)
    i.type = tarfile.DIRTYPE if directory else tarfile.REGTYPE
    i.mode = 0o700 if directory else 0o600
    i.uid = 504
    i.gid = 20
    i.mtime = 0
    i.size = 0 if directory else size
    return i


def fd_hash(fd):
    os.lseek(fd, 0, os.SEEK_SET)
    h, n = hashlib.sha256(), 0
    while True:
        b = os.read(fd, BUF)
        if not b:
            break
        h.update(b)
        n += len(b)
    return h.hexdigest(), n


def packet_allocated(fd):
    """All regular packet allocations, including external metadata and receipts."""
    total = 0
    for leaf in os.listdir(fd):
        s = os.stat(leaf, dir_fd=fd, follow_symlinks=False)
        if stat.S_ISDIR(s.st_mode):
            child = os.open(leaf, DIR_FLAGS, dir_fd=fd)
            try:
                total += packet_allocated(child)
            finally:
                os.close(child)
        else:
            require(stat.S_ISREG(s.st_mode), 'Unexpected frozen packet object type.')
            total += s.st_blocks * 512
    return total


def apply_full_metadata_fd(fd, row, cap, apply, mr):
    """FD form of the verified restore_metadata sequence; no GID fallback."""
    working = copy.deepcopy(row)
    m, _, _, _ = apply._meta(working)
    mode, flags = m['mode'], m['flags']
    m['mode'], m['flags'] = mode | 0o200, 0
    result = apply.apply_fd_metadata(fd, working)
    require(not result['blockers'] and not result['mismatches'],
            'Destination metadata API capability or ownership blocked exact restoration.')
    if flags:
        require(cap.LIB.fchflags(fd, flags) == 0, 'Exact destination BSD flag restoration failed.')
    errors = []
    apply._apply_xattrs_fd(fd, apply._meta(row)[3], errors)
    require(not errors, 'Final opaque xattr restoration failed.')
    os.fchmod(fd, mode)
    require(mr.expected_meta(cap.capture_fd(fd)) == mr.expected_meta(row),
            'Full destination Mac metadata differs after FD restoration.')


def restore_packet(packet_path, destination, concurrent=0):
    """Standalone archive-only operation: no .git/native/handles/source read calls."""
    packet = absolute_literal(packet_path)
    require(packet.is_relative_to(PROJECT / 'data'), 'Frozen packet must be in project data.')
    manifest_bytes = read_exact_file(packet / 'manifest.json', 64 * 1024**2)
    m = json.loads(manifest_bytes)
    require(m['schema'] == SCHEMA and m['plan_sha256'] == PLAN_SHA256
            and m['recipe_sha256'] == RECIPE_SHA256, 'Frozen manifest contract differs.')
    core = m['core']
    core_bytes = encoded(core)
    require(digest(core_bytes) == m['core_sha256'], 'Frozen metadata document hash differs.')
    capture_proof_bytes = read_exact_file(packet / 'capture-proof.json', 2 * 1024**2)
    capture_proof = json.loads(capture_proof_bytes)
    require(capture_proof['schema'] == SCHEMA and capture_proof['pass'] is True
            and capture_proof['manifest_sha256'] == digest(manifest_bytes)
            and capture_proof['archive_sha256'] == m['archive_sha256'],
            'Frozen capture PASS receipt does not bind this manifest/archive.')
    plan_bytes = read_exact_file(packet / 'plan.json', 32 * 1024**2)
    require(digest(plan_bytes) == PLAN_SHA256, 'Frozen accepted plan SHA differs.')
    frozen_plan = json.loads(plan_bytes)
    batch = next((b for b in frozen_plan['batches'] if b['batch_id'] == m['batch_id']), None)
    require(batch is not None and batch == core['batch_plan'], 'Frozen batch plan differs.')
    recipe_bytes = {name: read_exact_file(packet / 'recipes' / name, 2 * 1024**2)
                    for name in RECIPE_SHA256}
    cap, apply, mr = load_recipes(recipe_bytes, packet / 'recipes')
    program_bytes = read_exact_file(packet / 'program.py', 2 * 1024**2)
    require(digest(program_bytes) == m['program_sha256'], 'Frozen recovery program hash differs.')
    entries = core['source_entries']
    pre_bytes = read_exact_file(packet / 'metadata-before-bodies.json.gz', 32 * 1024**2)
    require(digest(pre_bytes) == core['metadata_before_bodies_sha256'],
            'Frozen metadata-before-bodies receipt differs.')
    active_admins = frozen_plan['summary']['current_managed_admin_ids']
    require(set(core['source_unit_paths']) == set(batch['original_paths'])
            and len(entries) == core['entry_count'], 'Frozen source path contract differs.')
    expected_counts = Counter()
    expected_bytes = 0
    unit_by_path = {u['path']: u for u in batch['units']}
    reject_overlap(batch['units'], core['consumer_contexts_before']['protected_log_paths']
                   + core['consumer_contexts_after']['protected_log_paths'])
    for rel, row in entries.items():
        require(row['unit_path'] in unit_by_path and allowed_unit(unit_by_path[row['unit_path']], active_admins)
                and rel == row['unit_path'] + ('' if row['local_path'] == '.' else '/' + row['local_path'])
                and allowed_entry(unit_by_path[row['unit_path']], row['local_path'], row['metadata']['type'])
                and not cap.protected(rel), 'Frozen source entry schema differs.')
        components(rel)
        expected_counts[row['metadata']['type']] += 1
        if row['metadata']['type'] == 'regular_file':
            require(row['bytes'] == row['metadata']['size_bytes'] and row['metadata']['nlink'] == 1
                    and BLOB.fullmatch(row['sha256']), 'Frozen file size/hash/link contract differs.')
            expected_bytes += row['bytes']
        require(row['metadata']['uid'] == 504 and row['metadata']['gid'] == 20,
                'Frozen original ownership differs.')
    require(dict(expected_counts) == core['type_counts'] and expected_bytes == batch['logical_bytes'],
            'Frozen entry counts/bytes differ from the accepted batch.')
    verify_frozen_source_plan(entries, batch)
    scaffolds = scaffold_paths(entries)
    require(scaffolds == core['scaffold_directories'], 'Frozen empty-directory layout differs.')
    dest = absolute_literal(destination)
    require(not dest.is_relative_to(packet) and not packet.is_relative_to(dest),
            'Actual restoration and frozen packet must have separate path boundaries.')
    proofpath = dest.parent / (dest.name + '-restoration-proof.json')
    proof_parent = open_dir(proofpath.parent)
    pfd = open_dir(packet)
    afd = None
    dfd = None
    try:
        try:
            os.stat(proofpath.name, dir_fd=proof_parent, follow_symlinks=False)
        except FileNotFoundError:
            pass
        else:
            raise GateError('Actual restoration proof already exists; never overwrite.')
        guard(pfd, batch['estimated_full_restore_new_bytes'], concurrent)
        archive_before = os.stat('values.tar.xz', dir_fd=pfd, follow_symlinks=False)
        require(stat.S_ISREG(archive_before.st_mode) and archive_before.st_nlink == 1,
                'Frozen archive is not one private regular file.')
        afd = os.open('values.tar.xz', FILE_FLAGS, dir_fd=pfd)
        archive_hash, archive_size = fd_hash(afd)
        require(archive_hash == m['archive_sha256'] and archive_size == m['archive_bytes']
                and stat_signature(archive_before) == stat_signature(os.fstat(afd)),
                'Frozen archive hash/size/identity changed.')
        dest, dfd = new_data_directory(destination)
        dirs = sorted(set(scaffolds) | {p for p, r in entries.items()
                                      if r['metadata']['type'] == 'directory'},
                      key=lambda p: (p.count('/'), p))
        for rel in dirs:
            parent, leaf = parent_at(dfd, rel)
            try:
                os.mkdir(leaf, 0o700, dir_fd=parent)
                os.fsync(parent)
            finally:
                os.close(parent)
        expected_members = {'metadata.json': core_bytes, 'plan.json': plan_bytes,
                            'program.py': program_bytes,
                            'metadata-before-bodies.json.gz': pre_bytes,
                            **{'recipes/' + n: b for n, b in recipe_bytes.items()}}
        expected_dirs = {'payload/' + rel for rel in dirs}
        expected_files = {'payload/' + rel: row for rel, row in entries.items()
                          if row['metadata']['type'] == 'regular_file'}
        seen = set()
        identities = set()
        restored_bytes = 0
        os.lseek(afd, 0, os.SEEK_SET)
        with os.fdopen(os.dup(afd), 'rb') as raw, tarfile.open(fileobj=raw, mode='r|xz') as tar:
            for member in tar:
                name = member.name.rstrip('/') if member.isdir() else member.name
                components(name)
                require(name not in seen and not member.linkname,
                        'Duplicate or linked archive member rejected.')
                seen.add(name)
                require(member.type in {tarfile.REGTYPE, tarfile.DIRTYPE},
                        'Archive symlink/hardlink/device/sparse/unknown type rejected.')
                require(set(member.pax_headers) <= {'path'}
                        and ('path' not in member.pax_headers
                             or member.pax_headers['path'].rstrip('/') == name),
                        'Unexpected archive PAX control/sparse metadata rejected.')
                if name in expected_dirs:
                    require(member.isdir() and member.size == 0, 'Explicit directory member differs.')
                    continue
                require(member.isfile() and not member.sparse, 'Archive member type differs.')
                stream = tar.extractfile(member)
                require(stream is not None, 'Missing opaque archive member stream.')
                if name in expected_members:
                    wanted = expected_members[name]
                    require(member.size == len(wanted) and stream.read(len(wanted) + 1) == wanted,
                            'Embedded packet metadata/program bytes differ from frozen siblings.')
                    continue
                require(name in expected_files, 'Unexpected archive file path rejected.')
                row = expected_files[name]
                rel = name[len('payload/'):]
                require(member.size == row['bytes'], 'Archive payload length differs.')
                fd = open_at(dfd, rel, create=True)
                try:
                    h, n = hashlib.sha256(), 0
                    for b in iter(lambda: stream.read(BUF), b''):
                        guard(dfd, max(0, batch['estimated_full_restore_new_bytes'] - restored_bytes), concurrent)
                        h.update(b)
                        n += len(b)
                        view = memoryview(b)
                        while view:
                            wrote = os.write(fd, view)
                            require(wrote > 0, 'Short actual restoration write.')
                            view = view[wrote:]
                    os.fsync(fd)
                    require(n == row['bytes'] and h.hexdigest() == row['sha256']
                            and fd_hash(fd) == (row['sha256'], row['bytes']),
                            'Archive stream or actual restored disk hash/size differs.')
                    s = os.fstat(fd)
                    identity = (s.st_dev, s.st_ino)
                    original = metadata_stat(row['metadata'])
                    require(identity != (original['device'], original['inode'])
                            and identity not in identities and s.st_nlink == 1,
                            'Actual restored file is not a private new inode.')
                    identities.add(identity)
                    apply_full_metadata_fd(fd, row['metadata'], cap, apply, mr)
                    os.fsync(fd)
                    restored_bytes += s.st_blocks * 512
                finally:
                    os.close(fd)
        require(seen == set(expected_members) | expected_dirs | set(expected_files),
                'Actual archive member/path set differs, including empty directories.')
        require(stat_signature(os.fstat(afd)) == stat_signature(archive_before)
                == stat_signature(os.stat('values.tar.xz', dir_fd=pfd, follow_symlinks=False)),
                'Frozen archive FD/path changed during actual restoration.')
        require(read_exact_file(packet / 'manifest.json', 64 * 1024**2) == manifest_bytes,
                'Frozen manifest changed during restoration.')
        actual = set()

        def walk(fd, prefix=''):
            for leaf in sorted(os.listdir(fd)):
                rel = prefix + leaf
                s = os.stat(leaf, dir_fd=fd, follow_symlinks=False)
                require(stat.S_ISDIR(s.st_mode) or stat.S_ISREG(s.st_mode),
                        'Unexpected restored object type.')
                actual.add(rel)
                if stat.S_ISDIR(s.st_mode):
                    child = os.open(leaf, DIR_FLAGS, dir_fd=fd)
                    try:
                        walk(child, rel + '/')
                    finally:
                        os.close(child)

        walk(dfd)
        require(actual == set(entries) | set(scaffolds), 'Actual disk path set differs.')
        checks = []
        # No traversal/body reads after final directory metadata and immediate times.
        ordered = sorted(entries, key=lambda p: (entries[p]['metadata']['type'] == 'directory',
                                                -p.count('/'), p))
        for rel in ordered:
            row = entries[rel]
            meta = row['metadata']
            fd = open_at(dfd, rel, directory=meta['type'] == 'directory')
            try:
                if meta['type'] == 'regular_file':
                    require(fd_hash(fd) == (row['sha256'], row['bytes']),
                            'Independent actual disk file hash/size proof failed.')
                apply_full_metadata_fd(fd, meta, cap, apply, mr)
                got = cap.capture_fd(fd)
                require(mr.expected_meta(got) == mr.expected_meta(meta),
                        'Independent full Mac metadata proof failed.')
                s = os.fstat(fd)
                original = metadata_stat(meta)
                require((s.st_dev, s.st_ino) != (original['device'], original['inode'])
                        and (s.st_nlink == 1 if meta['type'] == 'regular_file'
                             else s.st_nlink == original['nlink']),
                        'Independent private inode/nlink proof failed.')
                os.fsync(fd)
                wanted = mr.expected_meta(meta)
                # Full restoration already set the exact times before final flags.
                # Do not attempt a redundant utime through immutable BSD flags.
                s = os.fstat(fd)
                require(s.st_atime_ns == wanted['atime_ns'] and s.st_mtime_ns == wanted['mtime_ns'],
                        'Immediate exact original atime/mtime proof failed.')
                leaf_parent, leaf = parent_at(dfd, rel)
                try:
                    require(stat_signature(os.stat(leaf, dir_fd=leaf_parent, follow_symlinks=False))
                            == stat_signature(s), 'Actual restored leaf no longer maps to its proven FD.')
                finally:
                    os.close(leaf_parent)
                # The FD's full metadata was proven just before these exact-time writes.
                checks.append({'path': rel, 'type': meta['type'],
                               'actual_disk_sha_size_equal': meta['type'] == 'regular_file',
                               'full_mac_metadata_equal': True,
                               'immediate_original_atime_mtime_ns_equal': True,
                               'source_device': original['device'], 'source_inode': original['inode'],
                               'restored_device': s.st_dev, 'restored_inode': s.st_ino,
                               'source_nlink': original['nlink'], 'restored_nlink': s.st_nlink})
            finally:
                os.close(fd)
        os.fsync(dfd)
        fresh_destination = open_dir(dest)
        try:
            require((os.fstat(fresh_destination).st_dev, os.fstat(fresh_destination).st_ino)
                    == (os.fstat(dfd).st_dev, os.fstat(dfd).st_ino),
                    'Literal actual restoration destination no longer maps to its private FD.')
        finally:
            os.close(fresh_destination)
        guard(dfd, batch['metadata_tar_budget_bytes'], concurrent)
        proof = {'schema': SCHEMA, 'pass': True, 'utc': utc(), 'batch_id': m['batch_id'],
                 'frozen_packet': str(packet), 'manifest_sha256': digest(manifest_bytes),
                 'archive_sha256': archive_hash, 'archive_bytes': archive_size,
                 'core_sha256': m['core_sha256'], 'plan_sha256': PLAN_SHA256,
                 'actual_new_restoration_directory': str(dest),
                 'type_counts': dict(expected_counts), 'logical_regular_bytes': expected_bytes,
                 'exact_archive_member_and_disk_path_sets_equal': True,
                 'all_regular_file_actual_disk_sha_size_equal': True,
                 'all_full_mac_mode_uid_gid_birth_mtime_flags_acl_xattr_proofs_pass': True,
                 'all_private_inode_nlink_proofs_pass': True,
                 'all_immediate_original_atime_mtime_ns_proofs_pass': True,
                 'directory_storage_size_and_ctime_are_observational_not_recreated': True,
                 'source_git_global_config_or_current_registry_read': False,
                 'source_write_move_delete_or_retirement': False,
                 'per_entry_checks': checks}
        proof_bytes = encoded(proof)
        require(len(proof_bytes) <= batch['metadata_tar_budget_bytes'],
                'Restoration proof exceeded the pinned metadata budget.')
        write_new(proof_parent, proofpath.name, proof_bytes)
        return {'proof': str(proofpath), 'proof_sha256': digest(proof_bytes),
                'archive_sha256': archive_hash, 'entry_count': len(entries),
                'logical_regular_bytes': expected_bytes}
    finally:
        if dfd is not None:
            os.close(dfd)
        if afd is not None:
            os.close(afd)
        os.close(pfd)
        os.close(proof_parent)


def capture_batch(batch_id, destination, owner_admitted=False, concurrent=0):
    require(owner_admitted, 'Capture requires the assigned coordinator owner admission.')
    require(sys.platform == 'darwin' and os.getuid() == 504 and os.getgid() == 20,
            'This exact Mac/UID504/GID20 contract requires a specific compatible restorer.')
    plan_bytes = read_exact_file(PLAN, 32 * 1024**2)
    require(digest(plan_bytes) == PLAN_SHA256, 'Accepted six-batch plan SHA changed.')
    plan = json.loads(plan_bytes)
    require(len(plan['batches']) == 6 and plan['summary']['current_phase_reserve_bytes'] == FLOOR,
            'Pinned batch count/reserve contract differs.')
    batch = next((b for b in plan['batches'] if b['batch_id'] == batch_id), None)
    require(batch is not None and batch_id in {f'historical-remainder-{i:03d}' for i in range(1, 7)},
            'Only one of the six exact pinned batches is accepted.')
    units = batch['units']
    require([u['path'] for u in units] == batch['original_paths']
            and all(allowed_unit(u, plan['summary']['current_managed_admin_ids']) for u in units),
            'Pinned original source routing differs.')
    reject_overlap(units, [])
    packet = PROJECT / batch['proposed_archive_directory']
    require(packet.parent == ARCHIVES and packet.name == batch_id,
            'Batch packet destination differs from the exact plan.')
    dest_literal = absolute_literal(destination)
    require(dest_literal.is_relative_to(PROJECT / 'data') and dest_literal != PROJECT / 'data'
            and not dest_literal.is_relative_to(packet) and not packet.is_relative_to(dest_literal),
            'A separate explicit NEW actual restoration destination is required.')
    destination_parent = open_dir(dest_literal.parent)
    try:
        for leaf in [dest_literal.name, dest_literal.name + '-restoration-proof.json']:
            try:
                os.stat(leaf, dir_fd=destination_parent, follow_symlinks=False)
            except FileNotFoundError:
                continue
            raise GateError('Actual restoration destination/proof must be NEW before capture.')
    finally:
        os.close(destination_parent)
    recipe_bytes = {n: read_exact_file(ARCHIVES / 'recovery-recipes' / n, 2 * 1024**2)
                    for n in RECIPE_SHA256}
    cap, apply, _ = load_recipes(recipe_bytes, ARCHIVES / 'recovery-recipes')
    program_bytes = read_exact_file(absolute_literal(os.path.abspath(__file__)), 2 * 1024**2)
    arcfd = open_dir(ARCHIVES)
    lease = None
    rootfd = None
    outfd = None
    archive_fd = None
    try:
        lease = os.open('historical-batches.capture-lease', os.O_RDWR | os.O_CREAT
                        | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600, dir_fd=arcfd)
        require(stat.S_ISREG(os.fstat(lease).st_mode) and os.fstat(lease).st_nlink == 1,
                'Capture lease identity is not a private regular file.')
        fcntl.flock(lease, fcntl.LOCK_EX | fcntl.LOCK_NB)
        guard(arcfd, batch['incremental_reserved_new_bytes'], concurrent)
        heads_before = native_heads(plan['summary']['current_heads'])
        handles_before = no_handles(units)
        rootfd = open_dir(PROJECT)
        root_identity = (os.fstat(rootfd).st_dev, os.fstat(rootfd).st_ino)
        entries, ancestors = {}, {}
        for unit in units:
            p = Path(unit['path']).parent
            while str(p) != '.':
                rel = str(p)
                if rel not in ancestors:
                    ancestors[rel] = capture_entry(rootfd, rel, cap)
                p = p.parent
            entries.update(collect_unit(rootfd, unit, cap))
        counts = Counter(r['metadata']['type'] for r in entries.values())
        require(counts['regular_file'] == sum(u['metadata']['entry_counts'].get('regular', 0) for u in units)
                and counts['directory'] == len(units) + sum(u['metadata']['entry_counts'].get('directory', 0) for u in units),
                'Batch full metadata counts differ, including unit roots/empty directories.')
        # This is the first candidate payload/control body read, after ALL full metadata.
        contexts_before = protected_contexts(rootfd, heads_before, cap, apply)
        reject_overlap(units, contexts_before['protected_log_paths'])
        heads_ready = native_heads(plan['summary']['current_heads'])
        require(heads_ready['current_heads'] == heads_before['current_heads'],
                'Native HEAD/admin admission changed during metadata capture.')
        handles_ready = no_handles(units)
        os.mkdir(packet.name, 0o700, dir_fd=arcfd)
        outfd = os.open(packet.name, DIR_FLAGS, dir_fd=arcfd)
        os.fsync(arcfd)
        os.mkdir('recipes', 0o700, dir_fd=outfd)
        rfd = os.open('recipes', DIR_FLAGS, dir_fd=outfd)
        try:
            for n, b in recipe_bytes.items():
                write_new(rfd, n, b)
        finally:
            os.close(rfd)
        write_new(outfd, 'plan.json', plan_bytes)
        write_new(outfd, 'program.py', program_bytes)
        pre = {'schema': SCHEMA, 'utc': utc(), 'batch_id': batch_id,
               'plan_sha256': PLAN_SHA256, 'source_entries': entries,
               'source_ancestor_metadata': ancestors,
               'all_full_mac_metadata_captured_before_any_candidate_body_read': True}
        pre_bytes = gzip.compress(encoded(pre), compresslevel=9, mtime=0)
        write_new(outfd, 'metadata-before-bodies.json.gz', pre_bytes)
        scaffold = scaffold_paths(entries)
        core = {'schema': SCHEMA, 'batch_id': batch_id, 'batch_plan': batch,
                'plan_sha256': PLAN_SHA256, 'source_unit_paths': batch['original_paths'],
                'source_entries': entries, 'source_ancestor_metadata': ancestors,
                'type_counts': dict(counts), 'entry_count': len(entries),
                'scaffold_directories': scaffold,
                'metadata_before_bodies_sha256': digest(pre_bytes),
                'metadata_before_bodies_compression': 'gzip level9 mtime0; opaque full Mac metadata',
                'opaque_bodies_not_parsed_or_printed': True,
                'recipe_sha256': RECIPE_SHA256, 'program_sha256': digest(program_bytes),
                'heads_before': heads_before, 'handles_before': handles_before,
                'heads_ready': heads_ready, 'handles_ready': handles_ready,
                'consumer_contexts_before': contexts_before,
                'global_queue_state': 'unknown; not inspected',
                'exact_original_rehydration_required_before_future_HEAD_worktree_or_GitAI_reset': True}
        archive_fd = os.open('values.tar.xz', NEW_FLAGS, 0o600, dir_fd=outfd)
        archive_budget = batch['estimated_max_archive_new_bytes']
        remaining_restore = batch['estimated_full_restore_new_bytes']
        completed = 0

        def budget():
            n = os.fstat(archive_fd).st_size
            require(n <= archive_budget, 'Compressed archive exceeded its pinned worst-case budget.')
            used = packet_allocated(outfd)
            require(used <= archive_budget, 'Total packet allocation exceeded its pinned worst-case budget.')
            guard(outfd, archive_budget - used + remaining_restore, concurrent)

        class OpaqueReader:
            def __init__(self, fd):
                self.fd, self.hash, self.bytes = fd, hashlib.sha256(), 0

            def read(self, n):
                budget()
                b = os.read(self.fd, n)
                self.hash.update(b)
                self.bytes += len(b)
                return b

        with os.fdopen(os.dup(archive_fd), 'wb') as raw, lzma.LZMAFile(raw, 'w', preset=9) as xz, \
                tarfile.open(fileobj=xz, mode='w|', format=tarfile.PAX_FORMAT) as tar:
            dirs = sorted(set(scaffold) | {p for p, r in entries.items() if r['metadata']['type'] == 'directory'},
                          key=lambda p: (p.count('/'), p))
            for rel in dirs:
                tar.addfile(tar_info('payload/' + rel, directory=True))
            for rel in sorted(entries):
                row = entries[rel]
                if row['metadata']['type'] != 'regular_file':
                    continue
                budget()
                wanted = source_norm(row['metadata'], apply)
                require(source_norm(capture_entry(rootfd, rel, cap), apply) == wanted,
                        'Source full metadata/path CAS changed before body capture.')
                fd = open_at(rootfd, rel)
                try:
                    require(source_norm(cap.capture_fd(fd), apply) == wanted,
                            'Source opened body FD differs from its full metadata pin.')
                    r = OpaqueReader(fd)
                    tar.addfile(tar_info('payload/' + rel, row['metadata']['size_bytes']), r)
                    require(r.bytes == row['metadata']['size_bytes']
                            and source_norm(cap.capture_fd(fd), apply) == wanted
                            and source_norm(capture_entry(rootfd, rel, cap), apply) == wanted,
                            'Source FD/path/inode/ctime/full-metadata CAS changed during body capture.')
                    if rel.split('/')[-2:-1] == ['blobs']:
                        require(r.hash.hexdigest() == rel.split('/')[-1],
                                'Opaque GitAI blob SHA differs from its filename.')
                    row.update(bytes=r.bytes, sha256=r.hash.hexdigest())
                finally:
                    os.close(fd)
                completed += 1
                if completed % 100 == 0:
                    print(json.dumps({'batch_id': batch_id, 'captured_files': completed,
                                      'free_bytes': free_bytes(outfd)}), flush=True)
            # Full closure and fresh literal project/source ancestor checks, still no writes.
            for unit in units:
                current = collect_unit(rootfd, unit, cap)
                require(set(current) == {p for p, r in entries.items() if r['unit_path'] == unit['path']}
                        and all(source_norm(r['metadata'], apply) == source_norm(entries[p]['metadata'], apply)
                                for p, r in current.items()), 'Final source path/full metadata closure failed.')
            for rel, row in ancestors.items():
                require(source_norm(capture_entry(rootfd, rel, cap), apply) == source_norm(row, apply),
                        'Source ancestor full metadata CAS changed.')
            literal = open_dir(PROJECT)
            try:
                require((os.fstat(literal).st_dev, os.fstat(literal).st_ino) == root_identity,
                        'Literal project root no longer maps to the pinned project FD.')
            finally:
                os.close(literal)
            core['heads_after'] = native_heads(plan['summary']['current_heads'])
            core['consumer_contexts_after'] = protected_contexts(rootfd, core['heads_after'], cap, apply)
            require(core['consumer_contexts_after']['protected_log_paths'] == contexts_before['protected_log_paths']
                    and core['consumer_contexts_after']['marker_ids'] == contexts_before['marker_ids']
                    and core['consumer_contexts_after']['persistent_zero_byte_lock_controls'] == contexts_before['persistent_zero_byte_lock_controls'],
                    'Current consumer/marker reset contexts changed during capture.')
            reject_overlap(units, core['consumer_contexts_after']['protected_log_paths'])
            core['captured_utc'] = utc()
            core_bytes = encoded(core)
            bounded_controls = {'metadata.json': core_bytes, 'plan.json': plan_bytes,
                                'program.py': program_bytes,
                                'metadata-before-bodies.json.gz': pre_bytes,
                                **{'recipes/' + n: b for n, b in recipe_bytes.items()}}
            require(len(core_bytes) < batch['metadata_tar_budget_bytes'],
                    'Full metadata/control overhead exceeded its pinned per-batch budget.')
            for name, b in bounded_controls.items():
                tar.addfile(tar_info(name, len(b)), io.BytesIO(b))
        os.fchmod(archive_fd, 0o400)
        os.fsync(archive_fd)
        archive_sha, archive_bytes = fd_hash(archive_fd)
        require(archive_bytes <= archive_budget, 'Final compressed archive exceeded its pinned budget.')
        os.close(archive_fd)
        archive_fd = None
        os.close(rootfd)
        rootfd = None
        handles_after = no_handles(units)
        manifest = {'schema': SCHEMA, 'batch_id': batch_id, 'utc': utc(),
                    'plan_sha256': PLAN_SHA256, 'recipe_sha256': RECIPE_SHA256,
                    'program_sha256': digest(program_bytes), 'core_sha256': digest(core_bytes),
                    'archive_sha256': archive_sha, 'archive_bytes': archive_bytes,
                    'compression': 'xz preset9; one Python LZMA stream, one batch, one worker',
                    'core': core, 'handles_after': handles_after,
                    'source_write_move_delete': False, 'retirement_accepted': False}
        manifest_bytes = encoded(manifest)
        require(len(pre_bytes) + len(manifest_bytes) + len(plan_bytes) + len(program_bytes)
                + sum(map(len, recipe_bytes.values())) < batch['metadata_tar_budget_bytes'],
                'Frozen packet control overhead exceeded its pinned per-batch budget.')
        write_new(outfd, 'manifest.json', manifest_bytes)
        capture_proof = {'schema': SCHEMA, 'pass': True, 'utc': utc(), 'batch_id': batch_id,
                         'plan_sha256': PLAN_SHA256, 'manifest_sha256': digest(manifest_bytes),
                         'archive_sha256': archive_sha, 'archive_bytes': archive_bytes,
                         'full_source_metadata_before_bodies_sha256': digest(pre_bytes),
                         'type_counts': dict(counts), 'logical_regular_bytes': batch['logical_bytes'],
                         'all_blob_filename_and_opaque_body_sha_size_proofs_pass': True,
                         'all_source_fd_path_inode_ctime_full_non_atime_metadata_CAS_pass': True,
                         'fresh_native_head_admin_and_marker_reset_contexts_equal': True,
                         'source_handles_before_ready_after': [handles_before, handles_ready, handles_after],
                         'global_queue_state': 'unknown', 'source_write_move_delete': False,
                         'retirement_accepted': False}
        write_new(outfd, 'capture-proof.json', encoded(capture_proof))
        require(packet_allocated(outfd) <= archive_budget,
                'Frozen aggregate packet allocation exceeded its pinned archive/control budget.')
        guard(outfd, batch['estimated_full_restore_new_bytes'], concurrent)
        restoration = restore_packet(str(packet), destination, concurrent)
        proof = {'schema': SCHEMA, 'pass': True, 'utc': utc(), 'batch_id': batch_id,
                 'manifest_sha256': digest(manifest_bytes), 'archive_sha256': archive_sha,
                 'archive_bytes': archive_bytes, 'capture_proof_sha256': digest(encoded(capture_proof)),
                 'actual_restoration': restoration, 'retirement_accepted': False,
                 'source_write_move_delete': False,
                 'next_action': 'Coordinator reviews immutable proofs and exact rehydration ledger; separate retirement owner action only.'}
        require(packet_allocated(outfd) + len(encoded(proof)) + 65536 <= archive_budget,
                'Final PASS receipt would exceed the pinned aggregate packet budget.')
        write_new(outfd, 'preservation-proof.json', encoded(proof))
        require(packet_allocated(outfd) <= archive_budget,
                'Final aggregate packet allocation exceeded its pinned archive/control budget.')
        print(json.dumps({'preservation_pass': True, 'batch_id': batch_id,
                          'archive_bytes': archive_bytes, 'archive_sha256': archive_sha,
                          'actual_restoration_proof': restoration['proof'],
                          'source_write_move_delete': False}), flush=True)
    finally:
        for fd in [archive_fd, rootfd, outfd, lease, arcfd]:
            if fd is not None:
                os.close(fd)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    sub = parser.add_subparsers(dest='action', required=True)
    capture = sub.add_parser('capture', help='Coordinator-admitted one-batch capture AND actual new restoration.')
    capture.add_argument('--batch', required=True)
    capture.add_argument('--destination', required=True)
    capture.add_argument('--owner-admitted', action='store_true', help='Assigned owner has reviewed/admitted this exact batch.')
    capture.add_argument('--concurrent-reserved-bytes', type=int, default=0)
    restore = sub.add_parser('restore', help='Frozen-packet-only restoration; never reads original source or registry.')
    restore.add_argument('--packet', required=True)
    restore.add_argument('--destination', required=True)
    restore.add_argument('--concurrent-reserved-bytes', type=int, default=0)
    args = parser.parse_args()
    try:
        if args.action == 'capture':
            capture_batch(args.batch, args.destination, args.owner_admitted, args.concurrent_reserved_bytes)
        else:
            result = restore_packet(args.packet, args.destination, args.concurrent_reserved_bytes)
            print(json.dumps({'actual_restore_pass': True, **result}), flush=True)
    except BaseException as exc:
        # No automatic cleanup: partial new packets/restores remain inspectable.
        # Library diagnostics can contain opaque metadata; never print str(exc).
        message = str(exc) if isinstance(exc, GateError) else 'A bounded API/file-operation failure blocked exact preservation.'
        print(json.dumps({'pass': False, 'error_type': type(exc).__name__, 'reason': message,
                          'source_write_move_delete': False,
                          'partial_new_outputs_retained_for_owner_inspection': True}), file=sys.stderr)
        raise SystemExit(1) from None


if __name__ == '__main__':
    main()
