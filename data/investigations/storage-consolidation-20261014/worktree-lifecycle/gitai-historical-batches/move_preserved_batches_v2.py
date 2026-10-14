#!/usr/bin/env python3
"""DRAFT: journaled exclusive same-volume move of one fully conserved GitAI batch.

The coordinator owns execution. No deletion, GC, GitAI, reset, automatic resume,
source metadata write, or offsite action is implemented. No default batch exists.
"""
from __future__ import annotations

import argparse
import ctypes
from datetime import datetime, timezone
import fcntl
import gzip
import hashlib
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import types

sys.dont_write_bytecode = True
ROOT = Path('~/Documents/Dev/BalloonSpace')
OUT = ROOT / 'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches'
ARC = ROOT / 'data/archives/gitai-current-preservation-20261014'
COLD = ROOT / '__deprecated/storage-consolidation-20261014/gitai-cold-manual-gate'
IMAGES = ROOT / '__deprecated/storage-consolidation-20261014/gitai-restoration-tests'
PLAN_SHA = '7c7577ab8fbe0bc1867608d234602b5d6e61c821acea3de45fc429eb6fb0baf9'
RECIPE_SHA = {
    'capture_source_metadata.py': '2e13b04d6712c61ae320626d53045fc74198e9e243596a78ca7fe61982d98d95',
    'apply_source_metadata.py': 'dbfdaf56091d55c7b23e4ef0dc84687bd69e4ac6321dee6c6c399735d2c024db',
    'restore_metadata.py': '534976c6006bfd9eac3cf64880e83939663e6c1cfb225cd817927c6d366fa0eb',
}
SCHEMA = 'balloonspace-gitai-historical-batch-move/v1'
ATIME_ONLY_OBSERVATION_RETRIES = []
ADMISSION_SCHEMA = 'balloonspace-gitai-historical-batch-move-admission/v1'
RESERVE = 10 * 1024**3  # Latest AGENTS standing local-work floor; moves free zero bytes.
RECEIPT_BUDGET = 64 * 1024**2
DIR = os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW | os.O_CLOEXEC
FILE = os.O_RDONLY | os.O_NOFOLLOW | os.O_CLOEXEC
NEW = os.O_RDWR | os.O_CREAT | os.O_EXCL | os.O_NOFOLLOW | os.O_CLOEXEC
RENAME_EXCL = 4  # Installed SDK sys/stdio.h: renameatx_np(..., unsigned int).


class Blocked(RuntimeError):
    pass


def need(ok, reason):
    if not ok:
        raise Blocked(reason)


def utc():
    return datetime.now(timezone.utc).isoformat()


def data(obj):
    return json.dumps(obj, sort_keys=True, ensure_ascii=True, separators=(',', ':')).encode() + b'\n'


def sha(b):
    return hashlib.sha256(b).hexdigest()


def literal(path):
    p = Path(path)
    need(p.is_absolute() and str(p) == path and '..' not in p.parts,
         'Exact absolute literal path required.')
    return p


def parts(rel):
    xs = rel.split('/')
    need(all(x not in {'', '.', '..'} for x in xs) and '\\' not in rel and '\x00' not in rel,
         'Unsafe relative path.')
    return xs


def directory(path):
    fd = os.open('/', DIR)
    try:
        for name in literal(str(path)).parts[1:]:
            nxt = os.open(name, DIR, dir_fd=fd)
            os.close(fd)
            fd = nxt
        return fd
    except BaseException:
        os.close(fd)
        raise


def parent(rootfd, rel):
    xs = parts(rel)
    fd = os.dup(rootfd)
    try:
        for name in xs[:-1]:
            nxt = os.open(name, DIR, dir_fd=fd)
            os.close(fd)
            fd = nxt
        return fd, xs[-1]
    except BaseException:
        os.close(fd)
        raise


def exists(rootfd, rel):
    fd, name = parent(rootfd, rel)
    try:
        try:
            return os.stat(name, dir_fd=fd, follow_symlinks=False)
        except FileNotFoundError:
            return None
    finally:
        os.close(fd)


def mkdirs(rootfd, rel):
    """No-follow, owner-private scaffolds only; no leaf payload overwrite."""
    fd = os.dup(rootfd)
    try:
        for name in parts(rel):
            try:
                os.mkdir(name, 0o700, dir_fd=fd)
                os.fsync(fd)
            except FileExistsError:
                pass
            nxt = os.open(name, DIR, dir_fd=fd)
            s = os.fstat(nxt)
            need(s.st_uid == 504 and s.st_gid == 20, 'Destination scaffold ownership differs.')
            os.close(fd)
            fd = nxt
        return fd
    except BaseException:
        os.close(fd)
        raise


def signature(s):
    return (s.st_dev, s.st_ino, s.st_mode, s.st_uid, s.st_gid, s.st_size,
            s.st_nlink, getattr(s, 'st_flags', 0), s.st_mtime_ns, s.st_ctime_ns,
            getattr(s, 'st_blocks', 0))


def control(path, bound=64 * 1024**2):
    p = literal(str(path))
    need(p.is_relative_to(ROOT / 'data'), 'Proof/program inputs must stay outside RootDep in project data.')
    fd = directory(p.parent)
    leaf = None
    try:
        before = os.stat(p.name, dir_fd=fd, follow_symlinks=False)
        need(stat.S_ISREG(before.st_mode) and before.st_nlink == 1 and before.st_size <= bound,
             'Proof/program type, hardlink or size gate failed.')
        leaf = os.open(p.name, FILE, dir_fd=fd)
        need(signature(os.fstat(leaf)) == signature(before), 'Proof/program FD/path identity changed.')
        out = bytearray()
        while True:
            b = os.read(leaf, 1024**2)
            if not b:
                break
            out.extend(b)
            need(len(out) <= bound, 'Proof/program bound exceeded.')
        need(signature(before) == signature(os.fstat(leaf))
             == signature(os.stat(p.name, dir_fd=fd, follow_symlinks=False)),
             'Proof/program changed during bounded read.')
        return bytes(out)
    finally:
        if leaf is not None:
            os.close(leaf)
        os.close(fd)


def guarded_receipt(outfd, name, obj, compressed=False):
    b = gzip.compress(data(obj), compresslevel=9, mtime=0) if compressed else data(obj)
    need(len(b) <= RECEIPT_BUDGET, 'Receipt budget exceeded.')
    fd = os.open(name, NEW, 0o600, dir_fd=outfd)
    try:
        v = memoryview(b)
        while v:
            n = os.write(fd, v)
            need(n > 0, 'Short receipt write.')
            v = v[n:]
        os.fchmod(fd, 0o400)
        os.fsync(fd)
    finally:
        os.close(fd)
    os.fsync(outfd)
    return {'file': name, 'sha256': sha(b), 'bytes': len(b)}


def reserve(fd):
    s = os.fstatvfs(fd)
    need(s.f_bavail * s.f_frsize >= RESERVE + RECEIPT_BUDGET,
         'Standing 10 GiB floor plus bounded receipt allocation unavailable.')


def handles(paths):
    observations = []
    for p in paths:
        r = subprocess.run(['/usr/sbin/lsof', '-nP', '-Fpcafn', '+D', str(p)],
                           capture_output=True, timeout=60)
        need(r.returncode == 1 and not r.stdout and not r.stderr,
             'Open source/image handle or failed exact scoped lsof observation blocks rename.')
        observations.append({'path': str(p), 'utc': utc(), 'exit': 1,
                             'stdout_bytes': 0, 'stderr_bytes': 0})
    return observations


def archive_identity(packet, manifest, h, cap, apply, expected_identity=None):
    fd = directory(packet)
    leaf = None
    try:
        before = h.capture_entry(fd, 'values.tar.xz', cap)
        norm = h.source_norm(before, apply)
        need(before['type'] == 'regular_file' and before['nlink'] == 1,
             'Frozen carrier is not one private regular file.')
        if expected_identity is not None:
            need(norm == expected_identity, 'Frozen carrier identity/full metadata changed.')
        leaf = os.open('values.tar.xz', FILE, dir_fd=fd)
        got = h.fd_hash(leaf)
        need(got == (manifest['archive_sha256'], manifest['archive_bytes'])
             and h.source_norm(cap.capture_fd(leaf), apply) == norm
             and h.source_norm(h.capture_entry(fd, 'values.tar.xz', cap), apply) == norm,
             'Frozen carrier SHA/size/FD/path/full metadata stability differs.')
        return norm
    finally:
        if leaf is not None:
            os.close(leaf)
        os.close(fd)


def load_inputs(admission_path, admission_sha):
    raw = control(literal(admission_path), 1024**2)
    need(re.fullmatch('[0-9a-f]{64}', admission_sha) and sha(raw) == admission_sha,
         'Explicit immutable per-batch admission SHA differs.')
    a = json.loads(raw)
    need(a['schema'] == ADMISSION_SCHEMA and a['accepted_plan_sha256'] == PLAN_SHA,
         'Admission contract or accepted plan SHA differs.')
    batch_id = a['batch_id']
    need(batch_id in {f'historical-remainder-{i:03d}' for i in range(1, 7)}, 'Unknown pinned batch.')
    packet = ARC / batch_id
    proof_rows, proof_bytes = {}, {}
    for key in ['manifest', 'capture_proof', 'preservation_proof',
                'actual_restoration_proof', 'independent_review']:
        pin = a['proofs'][key]
        p = literal(pin['path'])
        b = control(p)
        need(re.fullmatch('[0-9a-f]{64}', pin['sha256']) and sha(b) == pin['sha256'],
             'A batch-specific immutable proof SHA differs.')
        proof_rows[key], proof_bytes[key] = json.loads(b), b
    for key, name in [('manifest', 'manifest.json'), ('capture_proof', 'capture-proof.json'),
                      ('preservation_proof', 'preservation-proof.json')]:
        need(a['proofs'][key]['path'] == str(packet / name), 'Packet proof path differs from the exact batch.')
    need(a['proofs']['independent_review']['path']
         == str(OUT / 'independent-review' / (batch_id + '-restore-review.json')),
         'Exact batch independent-review path differs.')
    m, c, p, r, luna = (proof_rows[k] for k in ['manifest', 'capture_proof', 'preservation_proof',
                                              'actual_restoration_proof', 'independent_review'])
    core = m['core']
    need(m['plan_sha256'] == PLAN_SHA and m['recipe_sha256'] == RECIPE_SHA
         and sha(data(core)) == m['core_sha256'], 'Frozen manifest/core/recipe contract differs.')
    plan_bytes = control(packet / 'plan.json', 32 * 1024**2)
    need(sha(plan_bytes) == PLAN_SHA, 'Frozen accepted plan SHA differs.')
    plan = json.loads(plan_bytes)
    six_pins = a['all_six_preservation_proof_sha256']
    need(set(six_pins) == {b['batch_id'] for b in plan['batches']},
         'All six captures must complete before any namespace move.')
    for b in plan['batches']:
        complete_bytes = control(ARC / b['batch_id'] / 'preservation-proof.json', 2 * 1024**2)
        complete = json.loads(complete_bytes)
        need(sha(complete_bytes) == six_pins[b['batch_id']] and complete['pass'] is True
             and complete['batch_id'] == b['batch_id'],
             'An exact pinned six-batch preservation completion is missing or changed.')
    batch = next((b for b in plan['batches'] if b['batch_id'] == batch_id), None)
    need(batch is not None and core['batch_plan'] == batch
         and core['source_unit_paths'] == batch['original_paths'], 'Frozen exact source unit plan differs.')
    program = control(packet / 'program.py', 2 * 1024**2)
    need(sha(program) == m['program_sha256'], 'Frozen packet recovery program SHA differs.')
    h = types.ModuleType('frozen_gitai_batch_program')
    h.__file__ = str(packet / 'program.py')
    exec(compile(program, h.__file__, 'exec'), h.__dict__)
    need(h.PLAN_SHA256 == PLAN_SHA and h.RECIPE_SHA256 == RECIPE_SHA,
         'Frozen program input pins differ from reviewed plan/recipes.')
    recipes = {name: control(packet / 'recipes' / name, 2 * 1024**2) for name in RECIPE_SHA}
    cap, apply, _ = h.load_recipes(recipes, packet / 'recipes')
    original_capture_fd = cap.capture_fd
    def bounded_capture_fd(fd):
        for attempt in range(3):
            before = os.fstat(fd)
            try:
                return original_capture_fd(fd)
            except RuntimeError as exc:
                after = os.fstat(fd)
                if (str(exc) != 'metadata changed during capture_fd'
                        or signature(before) != signature(after)
                        or before.st_atime_ns == after.st_atime_ns or attempt == 2):
                    raise
                ATIME_ONLY_OBSERVATION_RETRIES.append({
                    'device': before.st_dev, 'inode': before.st_ino,
                    'before_atime_ns': before.st_atime_ns,
                    'after_atime_ns': after.st_atime_ns, 'attempt': attempt + 1,
                    'all_non_atime_stat_fields_equal': True})
    cap.capture_fd = bounded_capture_fd
    entries = core['source_entries']
    h.verify_frozen_source_plan(entries, batch)
    files = core['type_counts']['regular_file']
    expected_paths = core['entry_count'] + len(core['scaffold_directories']) + 1
    need(len(entries) == core['entry_count'] and c['pass'] is True and p['pass'] is True
         and r['pass'] is True and luna['pass'] is True, 'Complete capture/preservation/restore/independent PASS required.')
    manifest_sha = a['proofs']['manifest']['sha256']
    archive_sha = m['archive_sha256']
    for proof in [c, p, r]:
        need(proof['archive_sha256'] == archive_sha and proof['manifest_sha256'] == manifest_sha,
             'A proof does not bind this exact frozen manifest/archive.')
    need(c['type_counts'] == core['type_counts'] and c['logical_regular_bytes'] == batch['logical_bytes']
         and c['all_blob_filename_and_opaque_body_sha_size_proofs_pass'] is True
         and c['all_source_fd_path_inode_ctime_full_non_atime_metadata_CAS_pass'] is True
         and c['fresh_native_head_admin_and_marker_reset_contexts_equal'] is True,
         'Exact source capture value/identity admission proof differs.')
    actual_binding = p['actual_restoration']
    need(p['capture_proof_sha256'] == a['proofs']['capture_proof']['sha256']
         and actual_binding['proof'] == a['proofs']['actual_restoration_proof']['path']
         and actual_binding['proof_sha256'] == a['proofs']['actual_restoration_proof']['sha256']
         and actual_binding['archive_sha256'] == archive_sha
         and actual_binding['entry_count'] == len(entries)
         and actual_binding['logical_regular_bytes'] == batch['logical_bytes'],
         'Preservation PASS does not bind the exact actual complete restoration.')
    for flag in ['exact_archive_member_and_disk_path_sets_equal',
                 'all_regular_file_actual_disk_sha_size_equal',
                 'all_full_mac_mode_uid_gid_birth_mtime_flags_acl_xattr_proofs_pass',
                 'all_private_inode_nlink_proofs_pass', 'all_immediate_original_atime_mtime_ns_proofs_pass']:
        need(r[flag] is True, 'A full actual-restoration conservation gate is not closed.')
    need(r['type_counts'] == core['type_counts'] and r['logical_regular_bytes'] == batch['logical_bytes']
         and r['source_git_global_config_or_current_registry_read'] is False
         and r['source_write_move_delete_or_retirement'] is False,
         'Actual restore identity/count/archive-only contract differs.')
    checks = r['per_entry_checks']
    need(len(checks) == len(entries) and {z['path'] for z in checks} == set(entries),
         'Actual restore per-entry private identity proof pathset differs.')
    image_identity = {}
    for z in checks:
        row = entries[z['path']]
        need(z['type'] == row['metadata']['type'] and z['full_mac_metadata_equal'] is True
             and z['immediate_original_atime_mtime_ns_equal'] is True,
             'Actual restore per-entry full Mac/time proof differs.')
        if z['type'] == 'regular_file':
            need(z['actual_disk_sha_size_equal'] is True and z['restored_nlink'] == 1,
                 'Actual restored file hash/private nlink proof differs.')
        image_identity[z['path']] = (z['restored_device'], z['restored_inode'], z['restored_nlink'])
    need(luna['archive_sha256'] == archive_sha and luna['manifest_sha256'] == manifest_sha
         and luna['owner_restoration_proof_sha256'] == a['proofs']['actual_restoration_proof']['sha256']
         and luna['expected_paths'] == expected_paths == luna['actual_paths']
         and luna['files'] == files and luna['logical_regular_bytes_hashed'] == batch['logical_bytes']
         and luna['all_files_new_private_inode_nlink1'] is True
         and luna['source_payloads_read'] is False,
         'Independent complete restore identity/count/private-inode proof differs.')
    for field in ['metadata_mismatch_entries', 'private_inode_or_nlink_failures',
                  'body_hash_or_stability_failures', 'immediate_timestamp_failures']:
        need(luna[field] == 0, 'Independent complete restore has an unresolved failure.')
    image = literal(r['actual_new_restoration_directory'])
    need(image.is_relative_to(ROOT / 'data') and not image.is_relative_to(packet)
         and a['proofs']['actual_restoration_proof']['path']
         == str(image.parent / (image.name + '-restoration-proof.json')),
         'Actual proven image/proof path binding differs.')
    carrier = archive_identity(packet, m, h, cap, apply)
    return a, raw, proof_rows, proof_bytes, packet, plan, batch, h, cap, apply, image, image_identity, carrier


def snapshot(rootfd, rootrel, h, cap, apply, expected=None, image_identity=None, extra_dirs=()):
    """FD-only opaque body SHA and all Mac/identity metadata; no interpretation."""
    rows = {}
    base = h.capture_entry(rootfd, rootrel, cap)
    need(base['type'] == 'directory', 'Move source is not a literal directory.')

    def visit(local):
        rel = rootrel + ('' if local == '.' else '/' + local)
        meta = h.capture_entry(rootfd, rel, cap)
        need(not cap.protected(rel), 'Secret-named or protected input requires a specific preservation decision.')
        norm = h.source_norm(meta, apply)
        need(meta['uid'] == 504 and meta['gid'] == 20, 'Move source ownership differs.')
        row = {'metadata': meta, 'norm': norm}
        if meta['type'] == 'regular_file':
            need(meta['nlink'] == 1, 'Unreviewed source/image hardlinks block move.')
            fd = h.open_at(rootfd, rel)
            try:
                need(h.source_norm(cap.capture_fd(fd), apply) == norm, 'Body FD differs from full path metadata.')
                body_sha, body_bytes = h.fd_hash(fd)
                need(h.source_norm(cap.capture_fd(fd), apply) == norm
                     and h.source_norm(h.capture_entry(rootfd, rel, cap), apply) == norm,
                     'Body FD/fresh path/inode/ctime/full metadata changed during hash.')
                row.update(sha256=body_sha, bytes=body_bytes)
            finally:
                os.close(fd)
        rows[local] = row
        if meta['type'] == 'directory':
            fd = h.open_at(rootfd, rel, directory=True)
            try:
                for name in sorted(os.listdir(fd)):
                    parts(name)
                    visit(name if local == '.' else local + '/' + name)
            finally:
                os.close(fd)

    visit('.')
    if expected is not None:
        need(set(rows) == set(expected) | set(extra_dirs), 'Exact move source/image pathset differs.')
        for local, frozen in expected.items():
            row = rows[local]
            got = apply._normalize_for_compare(row['metadata'])
            wanted = apply._normalize_for_compare(frozen['metadata'])
            got.pop('atime_ns', None)
            wanted.pop('atime_ns', None)
            need(got == wanted, 'Full frozen original Mac metadata differs before move.')
            if image_identity is None:
                need(row['norm'] == h.source_norm(frozen['metadata'], apply),
                     'Original source FD/path/inode/ctime/full non-atime archive CAS differs.')
            else:
                s = row['metadata']
                need((s['device'], s['inode'], s['nlink']) == image_identity[local],
                     'Actual restored image inode/device/nlink differs from bound actual proof.')
                original = h.metadata_stat(frozen['metadata'])
                need((s['device'], s['inode']) != (original['device'], original['inode']),
                     'Actual restored entry is not a private inode distinct from its original.')
            if row['metadata']['type'] == 'regular_file':
                need((row['sha256'], row['bytes']) == (frozen['sha256'], frozen['bytes']),
                     'Opaque move source/image SHA or byte length differs from frozen archive.')
        if image_identity is not None:
            need(len({(r['metadata']['device'], r['metadata']['inode']) for r in rows.values()}) == len(rows),
                 'Actual image has an unexpected shared file/directory inode.')
            for local in extra_dirs:
                m = rows[local]['metadata']
                need(m['type'] == 'directory' and m['uid'] == 504 and m['gid'] == 20
                     and m['mode'] == 0o700, 'Generated image root/scaffold directory contract differs.')
    # Full pathset/metadata closure after body reads (only atime is volatile).
    for local, row in rows.items():
        rel = rootrel + ('' if local == '.' else '/' + local)
        need(h.source_norm(h.capture_entry(rootfd, rel, cap), apply) == row['norm'],
             'Move snapshot final full metadata closure changed.')
    return rows


def equality(before, after, renamed_root=False):
    need(set(before) == set(after), 'Post-rename pathset differs.')
    for local, row in before.items():
        a, b = dict(row['norm']), dict(after[local]['norm'])
        if renamed_root and local == '.':
            a.pop('ctime_ns')
            b.pop('ctime_ns')
        need(a == b and row.get('sha256') == after[local].get('sha256')
             and row.get('bytes') == after[local].get('bytes'),
             'Same-inode rename changed body/metadata or non-root ctime.')


def protected(rootfd, contexts, plan, h, cap, apply):
    result = {'logs': {}, 'shared_admin_controls': {}}
    for rel in contexts['protected_log_paths']:
        result['logs'][rel] = snapshot(rootfd, rel, h, cap, apply)
    for aid in plan['summary']['current_managed_admin_ids']:
        rel = '.git/ai/worktrees/' + aid
        row = h.capture_entry(rootfd, rel, cap)
        result['shared_admin_controls'][rel] = {'.': {'metadata': row, 'norm': h.source_norm(row, apply)}}
        fd = h.open_at(rootfd, rel, directory=True)
        try:
            for name in sorted(os.listdir(fd)):
                if name == 'working_logs':
                    continue  # Only specific old children move; current logs are separately pinned.
                need(name in {'rewrite_log', 'logs', '.DS_Store'}, 'Unknown managed shared admin control requires review.')
                child = rel + '/' + name
                m = h.capture_entry(rootfd, child, cap)
                if m['type'] == 'directory':
                    result['shared_admin_controls'][child] = snapshot(rootfd, child, h, cap, apply)
                else:
                    need(m['type'] == 'regular_file' and m['nlink'] == 1, 'Managed shared control type/link changed.')
                    bodyfd = h.open_at(rootfd, child)
                    try:
                        digest, size = h.fd_hash(bodyfd)
                        need(h.source_norm(cap.capture_fd(bodyfd), apply) == h.source_norm(m, apply)
                             and h.source_norm(h.capture_entry(rootfd, child, cap), apply) == h.source_norm(m, apply),
                             'Managed shared control FD/path metadata changed during opaque hash.')
                    finally:
                        os.close(bodyfd)
                    result['shared_admin_controls'][child] = {'.': {'metadata': m,
                        'norm': h.source_norm(m, apply), 'sha256': digest, 'bytes': size}}
        finally:
            os.close(fd)
    return result


def assert_protected_equal(a, b):
    for group in a:
        need(set(a[group]) == set(b[group]), 'Protected workflow/control pathset changed.')
        for rel in a[group]:
            equality(a[group][rel], b[group][rel])


def main(admission_path, admission_sha, owner_admitted, manual_gate):
    need(owner_admitted and manual_gate, 'Assigned owner admission and exact manual rehydration gate required.')
    need(sys.platform == 'darwin' and os.getuid() == 504 and os.getgid() == 20,
         'Exact Mac UID504/GID20 owner contract required.')
    a, raw, proofs, proof_bytes, packet, plan, batch, h, cap, apply, image, image_ids, carrier_before = load_inputs(admission_path, admission_sha)
    batch_id = batch['batch_id']
    units = batch['units']
    core = proofs['manifest']['core']
    rootfd = directory(ROOT)
    arcfd = directory(ARC)
    lease = journal = outfd = None
    parents = []
    mutations = []
    journal_hash = hashlib.sha256()

    def event(row):
        b = data({'utc': utc(), **row})
        v = memoryview(b)
        while v:
            n = os.write(journal, v)
            need(n > 0, 'Short durable journal write.')
            v = v[n:]
        journal_hash.update(b)
        os.fsync(journal)

    try:
        reserve(rootfd)
        lease = os.open('historical-batches.capture-lease', os.O_RDWR | os.O_CREAT
                        | os.O_NOFOLLOW | os.O_CLOEXEC, 0o600, dir_fd=arcfd)
        need(stat.S_ISREG(os.fstat(lease).st_mode) and os.fstat(lease).st_nlink == 1,
             'Shared capture/move lease is not a private regular file.')
        fcntl.flock(lease, fcntl.LOCK_EX | fcntl.LOCK_NB)
        coldroot = COLD / batch_id
        imagedest = IMAGES / batch_id
        image_rel = str(image.relative_to(ROOT))
        need(not os.path.lexists(coldroot) and not os.path.lexists(imagedest),
             'Batch deprecated destination already exists; owner reconciliation required.')
        runroot = OUT / 'moves' / batch_id
        need(not os.path.lexists(runroot), 'Existing move attempt must be reconciled; never overwrite.')
        heads_before = h.native_heads(plan['summary']['current_heads'])
        contexts_before = h.protected_contexts(rootfd, heads_before, cap, apply)
        h.reject_overlap(units, contexts_before['protected_log_paths'])
        selected_before_handles = h.no_handles(units)
        image_before_handles = handles([image])
        protected_before = protected(rootfd, contexts_before, plan, h, cap, apply)
        before = {}
        for u in units:
            expected = {r['local_path']: r for r in core['source_entries'].values() if r['unit_path'] == u['path']}
            before[u['path']] = snapshot(rootfd, u['path'], h, cap, apply, expected=expected)
        image_before = snapshot(rootfd, image_rel, h, cap, apply, expected=core['source_entries'],
                                image_identity=image_ids, extra_dirs=['.', *core['scaffold_directories']])
        # Create all private parent scaffolds and preflight every source/dest/image
        # before the first source rename. Existing payload destinations always fail.
        runparent = mkdirs(rootfd, str(runroot.parent.relative_to(ROOT)))
        try:
            os.mkdir(runroot.name, 0o700, dir_fd=runparent)
            os.fsync(runparent)
            outfd = os.open(runroot.name, DIR, dir_fd=runparent)
        finally:
            os.close(runparent)
        coldparent = mkdirs(rootfd, str(coldroot.parent.relative_to(ROOT)))
        try:
            os.mkdir(coldroot.name, 0o700, dir_fd=coldparent)
            os.fsync(coldparent)
        finally:
            os.close(coldparent)
        actions = []
        for u in units:
            dest = ROOT / u['proposed_disposable_path']
            need(dest.is_relative_to(coldroot) and dest == coldroot / u['path'].removeprefix('.git/ai/'),
                 'Exact pinned .git/ai-relative deprecated target differs.')
            dfd = mkdirs(rootfd, str(dest.parent.relative_to(ROOT)))
            sfd, leaf = parent(rootfd, u['path'])
            parents.extend([sfd, dfd])
            need(os.fstat(sfd).st_dev == os.fstat(dfd).st_dev
                 == before[u['path']]['.']['metadata']['device'], 'Cross-volume source move rejected.')
            need(exists(rootfd, str(dest.relative_to(ROOT))) is None, 'Source deprecated destination collision.')
            actions.append({'source': u['path'], 'destination': str(dest.relative_to(ROOT)),
                            'source_parent_fd': sfd, 'source_leaf': leaf,
                            'destination_parent_fd': dfd, 'destination_leaf': dest.name,
                            'baseline': before[u['path']], 'kind': 'original_namespace'})
        dfd = mkdirs(rootfd, str(imagedest.parent.relative_to(ROOT)))
        sfd, leaf = parent(rootfd, image_rel)
        parents.extend([sfd, dfd])
        need(exists(rootfd, str(imagedest.relative_to(ROOT))) is None
             and os.fstat(sfd).st_dev == os.fstat(dfd).st_dev == image_before['.']['metadata']['device'],
             'Restoration image destination collision or cross-volume move rejected.')
        actions.append({'source': image_rel, 'destination': str(imagedest.relative_to(ROOT)),
                        'source_parent_fd': sfd, 'source_leaf': leaf,
                        'destination_parent_fd': dfd, 'destination_leaf': imagedest.name,
                        'baseline': image_before, 'kind': 'actual_archive_restoration_test'})
        saved_before = guarded_receipt(outfd, 'source-before.json.gz', before, True)
        saved_image = guarded_receipt(outfd, 'image-before.json.gz', image_before, True)
        saved_protected = guarded_receipt(outfd, 'protected-before.json.gz', protected_before, True)
        guarded_receipt(outfd, 'admission.json', a)
        ledger = {'schema': SCHEMA, 'batch_id': batch_id, 'accepted_plan_sha256': PLAN_SHA,
                  'admission_sha256': admission_sha, 'immutable_proofs': a['proofs'],
                  'frozen_packet': str(packet), 'frozen_archive_sha256': proofs['manifest']['archive_sha256'],
                  'exact_original_source_roots': batch['original_paths'],
                  'relocations': [{'original_project_relative_path': u['path'],
                                   'deprecated_project_relative_path': u['proposed_disposable_path'],
                                   'exact_rehydration_target': u['exact_rehydration_target']} for u in units],
                  'manual_gate': 'Before matching historical HEAD/worktree revival or GitAI reset/replay, recover from this frozen packet into a NEW project-data directory, verify the full opaque bytes and Mac metadata, then the assigned owner rehydrates each required namespace at its exact original path without overwriting any existing one. Validate native Git object identities and consumer quiescence first. No relocation/rehydration API compatibility is claimed.',
                  'archive_only_new_restore_entry': [str(packet / 'program.py'), 'restore', '--packet', str(packet),
                                                   '--destination', '<NEW absolute path under project data>'],
                  'restoration_test_image_source': str(image), 'restoration_test_image_destination': str(imagedest),
                  'retirement_or_deletion_accepted_by_this_script': False}
        saved_ledger = guarded_receipt(outfd, 'rehydration-ledger-entry.json', ledger)
        journal = os.open('rename-journal.jsonl', NEW, 0o600, dir_fd=outfd)
        os.fsync(outfd)
        event({'state': 'preflight_complete', 'batch_id': batch_id,
               'all_sources_destinations_image_preflighted': True,
               'all_sources_full_frozen_body_metadata_identity_CAS_pass': True,
               'rehydration_ledger_fsynced_before_first_move': saved_ledger,
               'selected_source_handles': selected_before_handles, 'image_handles': image_before_handles})
        # Repeat every source/image CAS after all scaffold/preflight work, before
        # any source mutation, then pin protected/native consumer state again.
        for action in actions:
            equality(action['baseline'], snapshot(rootfd, action['source'], h, cap, apply))
        selected_ready_handles = h.no_handles(units)
        image_ready_handles = handles([image])
        heads_ready = h.native_heads(plan['summary']['current_heads'])
        contexts_ready = h.protected_contexts(rootfd, heads_ready, cap, apply)
        need(heads_ready['current_heads'] == heads_before['current_heads']
             and contexts_ready['protected_log_paths'] == contexts_before['protected_log_paths']
             and contexts_ready['marker_ids'] == contexts_before['marker_ids']
             and contexts_ready['persistent_zero_byte_lock_controls']
             == contexts_before['persistent_zero_byte_lock_controls'], 'Native/protected/lock context changed before first move.')
        assert_protected_equal(protected_before, protected(rootfd, contexts_ready, plan, h, cap, apply))
        lib = cap.LIB
        lib.renameatx_np.argtypes = [ctypes.c_int, ctypes.c_char_p, ctypes.c_int, ctypes.c_char_p, ctypes.c_uint]
        lib.renameatx_np.restype = ctypes.c_int
        after = {}
        for ordinal, action in enumerate(actions, 1):
            fresh = snapshot(rootfd, action['source'], h, cap, apply)
            equality(action['baseline'], fresh)
            zero = handles([ROOT / action['source']])
            for rel, pinned in [(str(Path(action['source']).parent), action['source_parent_fd']),
                                (str(Path(action['destination']).parent), action['destination_parent_fd'])]:
                current = directory(ROOT / rel)
                try:
                    need((os.fstat(current).st_dev, os.fstat(current).st_ino)
                         == (os.fstat(pinned).st_dev, os.fstat(pinned).st_ino),
                         'Literal rename parent no longer maps to its pinned no-follow FD.')
                finally:
                    os.close(current)
            need(exists(rootfd, action['destination']) is None, 'Last-moment destination collision.')
            st = os.stat(action['source_leaf'], dir_fd=action['source_parent_fd'], follow_symlinks=False)
            need(signature(st) == h.stat_signature_from_metadata(fresh['.']['metadata']),
                 'Rename source parent/leaf FD no longer maps to full source CAS.')
            event({'state': 'intent', 'ordinal': ordinal, 'kind': action['kind'],
                   'source': action['source'], 'destination': action['destination'],
                   'source_root_metadata': fresh['.']['metadata'], 'fresh_zero_handles': zero,
                   'rename_API': 'renameatx_np(RENAME_EXCL=4); installed SDK sys/stdio.h'})
            rc = lib.renameatx_np(action['source_parent_fd'], os.fsencode(action['source_leaf']),
                                 action['destination_parent_fd'], os.fsencode(action['destination_leaf']), RENAME_EXCL)
            need(rc == 0, 'Exclusive same-volume rename failed; inspect durable intent before retry.')
            mutations.append({'source': action['source'], 'destination': action['destination']})
            os.fsync(action['source_parent_fd'])
            os.fsync(action['destination_parent_fd'])
            moved = snapshot(rootfd, action['destination'], h, cap, apply)
            equality(fresh, moved, renamed_root=True)
            need(exists(rootfd, action['source']) is None, 'Original source path is present after exclusive rename.')
            after[action['source']] = moved
            event({'state': 'completed', 'ordinal': ordinal, 'kind': action['kind'],
                   'source': action['source'], 'destination': action['destination'],
                   'same_inode_full_metadata_body_pathset_equal': True,
                   'descendant_ctime_exact': True,
                   'root_ctime_before': fresh['.']['metadata']['ctime_ns'],
                   'root_ctime_after': moved['.']['metadata']['ctime_ns']})
        heads_after = h.native_heads(plan['summary']['current_heads'])
        contexts_after = h.protected_contexts(rootfd, heads_after, cap, apply)
        remaining_markers = [z for z in contexts_before['marker_ids']
                             if not any(z['path'].startswith(u['path'] + '/') for u in units)]
        need(heads_after['current_heads'] == heads_before['current_heads']
             and contexts_after['protected_log_paths'] == contexts_before['protected_log_paths']
             and contexts_after['marker_ids'] == remaining_markers
             and contexts_after['persistent_zero_byte_lock_controls']
             == contexts_before['persistent_zero_byte_lock_controls'],
             'Native/current consumer or unmoved marker/lock controls changed after batch move.')
        protected_after = protected(rootfd, contexts_after, plan, h, cap, apply)
        assert_protected_equal(protected_before, protected_after)
        saved_after = guarded_receipt(outfd, 'source-and-image-after.json.gz', after, True)
        saved_protected_after = guarded_receipt(outfd, 'protected-after.json.gz', protected_after, True)
        handles_after = handles([ROOT / z['destination'] for z in mutations])
        # Every immutable dependency/proof survives outside RootDep and remains byte-exact.
        for key, b in proof_bytes.items():
            need(control(literal(a['proofs'][key]['path'])) == b, 'Frozen proof input changed during relocation.')
        archive_identity(packet, proofs['manifest'], h, cap, apply, carrier_before)
        reserve(rootfd)
        event({'state': 'batch_complete', 'batch_id': batch_id, 'source_unit_count': len(units),
               'restoration_image_count': 1, 'attributed_bytes_freed': 0})
        os.fchmod(journal, 0o400)
        os.fsync(journal)
        result = {'schema': SCHEMA, 'pass': True, 'utc': utc(), 'batch_id': batch_id,
                  'admission_sha256': admission_sha, 'accepted_plan_sha256': PLAN_SHA,
                  'immutable_input_proofs': a['proofs'], 'source_unit_count': len(units),
                  'all_six_preservation_proof_sha256': a['all_six_preservation_proof_sha256'],
                  'frozen_carrier_full_identity_before_after_equal': True,
                  'original_type_counts': core['type_counts'], 'original_logical_regular_bytes': batch['logical_bytes'],
                  'source_before_receipt': saved_before, 'image_before_receipt': saved_image,
                  'source_and_image_after_receipt': saved_after,
                  'protected_before_receipt': saved_protected, 'protected_after_receipt': saved_protected_after,
                  'rehydration_ledger': saved_ledger, 'intent_completion_journal_sha256': journal_hash.hexdigest(),
                  'heads_before': heads_before, 'heads_ready': heads_ready, 'heads_after': heads_after,
                  'consumer_contexts_before': contexts_before, 'consumer_contexts_after': contexts_after,
                  'selected_ready_zero_handles': selected_ready_handles, 'image_ready_zero_handles': image_ready_handles,
                  'destinations_after_zero_handles': handles_after, 'completed_moves': mutations,
                  'all_original_source_and_actual_image_inodes_sha_bytes_full_mac_metadata_pathsets_preserved': True,
                  'only_each_moved_root_ctime_has_native_rename_exception': True,
                  'all_descendant_ctime_equal': True, 'atime_only_read_volatile': True,
                  'seven_original_current_contexts_and_managed_shared_controls_unchanged': True,
                  'zero_byte_project_locks_unmoved_and_unchanged': True,
                  'no_global_queued_state_claim': True, 'no_GitAI_GC_delete_or_source_metadata_write': True,
                  'attributed_bytes_freed': 0, 'root_owns_any_later_deprecated_deletion': True,
                  'bounded_atime_only_observation_retries': ATIME_ONLY_OBSERVATION_RETRIES}
        guarded_receipt(outfd, 'relocation-proof.json', result)
        print(json.dumps({'pass': True, 'batch_id': batch_id, 'source_units_moved': len(units),
                          'restoration_image_moved': True, 'attributed_bytes_freed': 0}), flush=True)
    except BaseException as exc:
        if journal is not None:
            event({'state': 'blocked', 'error_type': type(exc).__name__,
                   'completed_moves': mutations, 'owner_reconciliation_required': True})
        raise
    finally:
        for fd in [journal, outfd, lease, arcfd, rootfd, *parents]:
            if fd is not None:
                os.close(fd)


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--admission', required=True)
    parser.add_argument('--admission-sha256', required=True)
    parser.add_argument('--owner-admitted', action='store_true')
    parser.add_argument('--manual-historical-rehydrate-gate', action='store_true')
    args = parser.parse_args()
    try:
        main(args.admission, args.admission_sha256, args.owner_admitted, args.manual_historical_rehydrate_gate)
    except BaseException as exc:
        print(json.dumps({'pass': False, 'error_type': type(exc).__name__,
                          'reason': str(exc) if isinstance(exc, Blocked) else 'A bounded operation failed; inspect the durable attempt.',
                          'owner_reconciliation_required': True, 'automatic_cleanup_rollback_or_resume': False}), file=sys.stderr)
        raise SystemExit(1) from None
