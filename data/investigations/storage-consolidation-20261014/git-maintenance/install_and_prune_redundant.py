#!/usr/bin/env python3
"""Install a verified conserving pack, then native-prune only represented loose IDs.

No reachability selection, expiry, branch rewrite or manual object deletion.
Requires the independent review and isolated recovery proof before any mutation.
"""
import gzip
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import subprocess

ROOT = Path('~/Documents/Dev/BalloonSpace')
OUT = ROOT / 'data/investigations/storage-consolidation-20261014/git-maintenance'
OBJ = ROOT / '.git/objects'
M = runpy.run_path(str(OUT / 'inventory_and_pack.py'), run_name='conservation_helpers')
utc = M['utc']; sha = M['sha']; state = M['state']
ENV = dict(M['ENV'], GIT_NO_REPLACE_OBJECTS='1', GIT_NO_LAZY_FETCH='1')
GIT = ['/usr/bin/git', '-c', 'gc.auto=0', '-c', 'maintenance.auto=false', '-c', 'pack.threads=1', '-c', 'core.deltaBaseCacheLimit=64m', '--no-optional-locks', '-C', str(ROOT)]

def write(name, value):
    (OUT / name).write_text(json.dumps(value, indent=2) + '\n')

def free():
    s = os.statvfs(ROOT)
    return s.f_bavail * s.f_frsize

def require_floor():
    if free() < 10 * 1024**3:
        raise RuntimeError('Below the authorized 10GiB reserve; no cleanup proceeds.')

def command(args, prefix, allowed=(0,)):
    started = utc()
    with (OUT / (prefix + '.stdout.txt')).open('wb') as out, (OUT / (prefix + '.stderr.txt')).open('wb') as err:
        r = subprocess.run(GIT + args, stdout=out, stderr=err, env=ENV)
    result = {'command': GIT + args, 'started_utc': started, 'completed_utc': utc(), 'exit_code': r.returncode}
    write(prefix + '.json', result)
    if r.returncode not in allowed:
        raise RuntimeError(prefix + ' failed: ' + (OUT / (prefix + '.stderr.txt')).read_text()[:2000])
    return result

def compare_reference_state(before, suffix):
    current = state()
    write('reference-state-' + suffix + '.json', current)
    if {k: v for k, v in before.items() if k != 'captured_utc'} != {k: v for k, v in current.items() if k != 'captured_utc'}:
        raise RuntimeError('Main references, reflogs, indexes or worktree metadata changed: ' + suffix)

def scoped_handles(suffix):
    r = subprocess.run(['/usr/sbin/lsof', '-Fpcfatn', '+D', str(OBJ)], capture_output=True)
    (OUT / ('object-handles-' + suffix + '.txt')).write_bytes(r.stdout)
    (OUT / ('object-handles-' + suffix + '.stderr.txt')).write_bytes(r.stderr)
    if r.returncode not in (0, 1) or r.stderr:
        raise RuntimeError('Scoped handle freshness could not be established.')
    writers = [line for line in r.stdout.splitlines() if line in (b'aw', b'au')]
    if writers:
        raise RuntimeError('Native object store has an active writable handle.')
    return {'captured_utc': utc(), 'lsof_exit_code': r.returncode, 'writable_handles': 0}

def loose_namespace():
    rows = []
    for directory in sorted(OBJ.iterdir()):
        if directory.is_dir() and not directory.is_symlink() and re.fullmatch('[0-9a-f]{2}', directory.name):
            for p in sorted(directory.iterdir()):
                if not re.fullmatch('[0-9a-f]{38}', p.name) or not p.is_file() or p.is_symlink():
                    raise RuntimeError('Unclassified loose namespace entry: ' + str(p))
                s = p.stat()
                rows.append({'object_id': directory.name + p.name, 'path': str(p.relative_to(ROOT)), 'bytes': s.st_size,
                             'allocated_bytes': s.st_blocks * 512, 'inode': s.st_ino, 'device': s.st_dev, 'mode': s.st_mode,
                             'uid': s.st_uid, 'gid': s.st_gid, 'mtime_ns': s.st_mtime_ns, 'nlink': s.st_nlink})
    return rows

def auxiliary():
    result = []
    for base in [OBJ / 'info']:
        for parent, dirs, files in os.walk(base, followlinks=False):
            if any((Path(parent) / name).is_symlink() for name in dirs):
                raise RuntimeError('Unexpected auxiliary symlink.')
            for name in sorted(files):
                p = Path(parent) / name
                if p.is_symlink(): raise RuntimeError('Unexpected auxiliary symlink.')
                s = p.stat()
                result.append({'path': str(p.relative_to(ROOT)), 'bytes': s.st_size, 'sha256': sha(p), 'inode': s.st_ino,
                               'device': s.st_dev, 'mode': s.st_mode, 'uid': s.st_uid, 'gid': s.st_gid, 'mtime_ns': s.st_mtime_ns})
    p = OBJ / 'maintenance.lock'
    if p.exists():
        s = p.stat()
        result.append({'path': str(p.relative_to(ROOT)), 'bytes': s.st_size, 'sha256': sha(p), 'inode': s.st_ino,
                       'device': s.st_dev, 'mode': s.st_mode, 'uid': s.st_uid, 'gid': s.st_gid, 'mtime_ns': s.st_mtime_ns})
    return sorted(result, key=lambda row: row['path'])

def verify_retained_lock():
    pinned = json.loads((OUT / 'retained-auxiliary-before.json').read_text())
    p = ROOT / pinned['path']; s = p.stat()
    fresh = {'bytes': s.st_size, 'sha256': sha(p), 'inode': s.st_ino, 'device': s.st_dev, 'mode': s.st_mode,
             'uid': s.st_uid, 'gid': s.st_gid, 'mtime_ns': s.st_mtime_ns, 'ctime_ns': s.st_ctime_ns, 'flags': s.st_flags}
    if any(pinned[k] != v for k, v in fresh.items()):
        raise RuntimeError('Retained original auxiliary lock metadata changed.')

def verify_namespace(suffix, installed=False, allow_removed_empty_hex_dirs=False):
    pinned_rows = json.loads((OUT / 'object-top-namespace-before-attempt02.json').read_text())
    pinned = {row['name']: row['kind'] for row in pinned_rows}
    if not all(row['allowed'] for row in pinned_rows):
        raise RuntimeError('Pre-generation namespace was not fully classified.')
    current = {}
    for p in sorted(OBJ.iterdir()):
        current[p.name] = 'symlink' if p.is_symlink() else 'directory' if p.is_dir() else 'file' if p.is_file() else 'other'
    missing = sorted(set(pinned) - set(current))
    if set(current) - set(pinned) or any(current[k] != pinned[k] for k in current):
        raise RuntimeError('Native object top-level names or kinds changed: ' + suffix)
    if missing and (not allow_removed_empty_hex_dirs or any(not re.fullmatch('[0-9a-f]{2}', k) or pinned[k] != 'directory' for k in missing)):
        raise RuntimeError('Unintended native object top-level removal: ' + suffix)
    baseline = json.loads((OUT / 'inventory-before.json').read_text())
    generation = json.loads((OUT / 'pack-generation-attempt-02.json').read_text())
    expected_pack_names = {Path(row['path']).name for row in baseline['old_packs']}
    if installed:
        expected_pack_names.update(Path(row['path']).name for row in generation['packs'])
        expected_pack_names.update(Path(row['path']).stem + '.keep' for row in baseline['old_packs'] + generation['packs'] if row['path'].endswith('.pack'))
    pack_members = list((OBJ / 'pack').iterdir())
    if {p.name for p in pack_members} != expected_pack_names or any(p.is_symlink() or not p.is_file() for p in pack_members):
        raise RuntimeError('Native pack member namespace changed: ' + suffix)
    write('object-namespace-' + suffix + '.json', {'captured_utc': utc(), 'pass': True, 'names_and_kinds': current,
          'pack_file_names': sorted(expected_pack_names), 'native_prune_removed_only_empty_hex_directories': missing})

def object_ids():
    ids = {r['object_id'] for r in loose_namespace()}
    for p in sorted((OBJ / 'pack').glob('*.idx')):
        with p.open('rb') as stream:
            r = subprocess.run(['/usr/bin/git', 'show-index'], stdin=stream, capture_output=True, env=ENV, check=True)
        ids.update(line.split()[1].decode() for line in r.stdout.splitlines())
    return sorted(ids)

def all_metadata(ids, suffix):
    r = subprocess.run(GIT + ['cat-file', '--batch-check=%(objectname) %(objecttype) %(objectsize)'], input=('\n'.join(ids) + '\n').encode(), capture_output=True, env=ENV, check=True)
    (OUT / ('all-object-metadata-' + suffix + '.txt')).write_bytes(r.stdout)
    return r.stdout

def fsync_directory(p):
    fd = os.open(p, os.O_RDONLY)
    try: os.fsync(fd)
    finally: os.close(fd)

def verify_keep_markers(journal):
    for row in journal['keep_markers']:
        p = ROOT / row['path']
        if p.is_symlink() or not p.is_file() or p.stat().st_size != row['bytes'] or sha(p) != row['sha256']:
            raise RuntimeError('Conserving retention marker changed or disappeared.')

def main():
    if (OUT / 'installation-journal.json').exists():
        raise RuntimeError('An installation receipt exists; do not repeat mutations automatically.')
    proof = json.loads((OUT / 'conservation-proof-before-install.json').read_text())
    review = json.loads((OUT / 'review/approval.json').read_text())
    if proof.get('pass') is not True or review.get('pass') is not True:
        raise RuntimeError('Passing conservation proof and independent review are required.')
    if review.get('proof_sha256') != sha(OUT / 'conservation-proof-before-install.json') or review.get('install_script_sha256') != sha(Path(__file__)):
        raise RuntimeError('Independent review must pin the exact passing proof and mutation script.')
    baseline = json.loads((OUT / 'inventory-before.json').read_text())
    before_refs = json.loads((OUT / 'reference-state-before.json').read_text())
    generation = json.loads((OUT / 'pack-generation-attempt-02.json').read_text())
    selected = set((OUT / 'selected-loose-ids.txt').read_text().splitlines())
    expected_ids = (OUT / 'all-object-ids-before.txt').read_text().splitlines()
    original_metadata = [line.split()[:3] for line in (OUT / 'all-object-metadata-before.txt').read_text().splitlines()]
    expected_metadata = ('\n'.join(' '.join(parts) for parts in original_metadata) + '\n').encode()
    require_floor()
    verify_namespace('pre-install')
    compare_reference_state(before_refs, 'pre-install')
    if object_ids() != expected_ids:
        raise RuntimeError('Native object IDs changed while references were paused.')
    current_loose = loose_namespace()
    with gzip.open(OUT / 'loose-object-files-before.jsonl.gz', 'rt') as stream:
        pinned = [json.loads(line) for line in stream]
    if [{k: v for k, v in row.items() if k != 'nlink'} for row in current_loose] != pinned:
        raise RuntimeError('Original loose file identities or metadata changed.')
    write('loose-cleanup-preflight.json', {'captured_utc': utc(), 'objects': len(current_loose),
           'logical_bytes': sum(r['bytes'] for r in current_loose), 'allocated_bytes': sum(r['allocated_bytes'] for r in current_loose),
           'files_with_multiple_hardlinks': sum(r['nlink'] != 1 for r in current_loose)})
    auxiliary_before = auxiliary(); write('object-auxiliary-before-cleanup.json', auxiliary_before)
    verify_retained_lock()
    marker = json.loads((OUT / 'gitai-indirect-references-before.json').read_text())
    marker_source = ROOT / marker['source_path']
    if sha(marker_source) != marker['source_sha256']:
        raise RuntimeError('GitAI marker evidence changed.')
    for row in baseline['old_packs'] + generation['packs']:
        if sha(ROOT / row['path']) != row['sha256']:
            raise RuntimeError('Immutable original/candidate pack artifact changed.')
    handle_before = scoped_handles('immediately-before-install')
    source_fsck = json.loads((OUT / 'fsck-before.json').read_text())
    if source_fsck['exit_code'] != 0: raise RuntimeError('Original fsck did not pass.')
    journal = {'schema': 'balloonspace-native-git-installation/v1', 'started_utc': utc(),
               'authorization': '2026-10-14 direct user authorization recorded in authorization-and-plan.json',
               'proof_sha256': sha(OUT / 'conservation-proof-before-install.json'),
               'independent_review_sha256': sha(OUT / 'review/approval.json'), 'free_bytes_before_install': free(),
               'fresh_handle_check': handle_before, 'installed': [], 'keep_markers': [], 'loose_cleanup_performed': False}
    write('installation-journal.json', journal)
    pack_dir = OBJ / 'pack'
    bases = sorted({Path(r['path']).stem for r in baseline['old_packs'] + generation['packs'] if r['path'].endswith('.pack')})
    for name in bases:
        keep = pack_dir / (name + '.keep')
        if keep.exists(): raise RuntimeError('Unexpected preexisting keep marker: ' + str(keep))
        with keep.open('x') as stream:
            stream.write('BalloonSpace conserving maintenance 2026-10-14: retain every original object, including unreachable and GitAI indirect references. See data/investigations/storage-consolidation-20261014/git-maintenance/README.md before changing this retention marker.\n')
            stream.flush(); os.fsync(stream.fileno())
        journal['keep_markers'].append({'path': str(keep.relative_to(ROOT)), 'sha256': sha(keep), 'bytes': keep.stat().st_size, 'allocated_bytes': keep.stat().st_blocks * 512})
        write('installation-journal.json', journal)
    # Pack payload first; reverse index next; discoverable index last. Links are atomic,
    # same-volume immutable storage, never overwriting an existing destination.
    ordered = sorted(generation['packs'], key=lambda row: {'.pack': 0, '.rev': 1, '.idx': 2}[Path(row['path']).suffix])
    for row in ordered:
        source = ROOT / row['path']; target = pack_dir / source.name
        if target.exists(): raise RuntimeError('Destination already exists; no overwrite.')
        os.link(source, target)
        if source.stat().st_ino != target.stat().st_ino or sha(target) != row['sha256']:
            raise RuntimeError('Atomic pack installation verification failed.')
        journal['installed'].append({'path': str(target.relative_to(ROOT)), 'source': row['path'], 'sha256': row['sha256'],
                                     'bytes': row['bytes'], 'allocated_bytes': target.stat().st_blocks * 512, 'inode': target.stat().st_ino})
        write('installation-journal.json', journal)
    fsync_directory(pack_dir)
    require_floor()
    verify_namespace('pre-prune', installed=True)
    verify_keep_markers(journal)
    compare_reference_state(before_refs, 'pre-prune')
    if object_ids() != expected_ids or all_metadata(expected_ids, 'installed-pre-prune') != expected_metadata:
        raise RuntimeError('Installed all-object inventory differs; originals remain.')
    dryrun = command(['prune-packed', '--dry-run'], 'prune-packed-dry-run')
    dry_ids = set()
    for line in (OUT / 'prune-packed-dry-run.stdout.txt').read_text().splitlines():
        match = re.fullmatch(r'rm -f (.*)/([0-9a-f]{2})/([0-9a-f]{38})', line)
        if not match or Path(match.group(1)).resolve() != OBJ.resolve():
            raise RuntimeError('Unclassified prune-packed dry-run entry: ' + line)
        dry_ids.add(match.group(2) + match.group(3))
    if dry_ids != selected:
        raise RuntimeError('Dry-run must equal the exact fully verified selected loose IDs.')
    write('prune-packed-scope-proof.json', {'pass': True, 'captured_utc': utc(), 'exact_redundant_loose_ids': len(dry_ids),
                                         'all_represented_and_content_verified': True, 'no_unrepresented_deletion': True,
                                         'dry_run_stdout_sha256': sha(OUT / 'prune-packed-dry-run.stdout.txt')})
    scoped_handles('immediately-before-prune')
    verify_namespace('immediately-before-prune', installed=True)
    verify_keep_markers(journal)
    compare_reference_state(before_refs, 'immediately-before-prune')
    require_floor()
    pruning = command(['prune-packed'], 'prune-packed-apply')
    journal['loose_cleanup_performed'] = True; journal['prune_completed_utc'] = utc()
    write('installation-journal.json', journal)
    after_ids = object_ids(); (OUT / 'all-object-ids-after.txt').write_text('\n'.join(after_ids) + '\n')
    if after_ids != expected_ids or all_metadata(after_ids, 'after') != expected_metadata:
        raise RuntimeError('Post-prune ID/type/size conservation mismatch.')
    after_loose = loose_namespace()
    if after_loose: raise RuntimeError('Unexpected remaining/new loose objects require investigation.')
    verify_namespace('after-prune', installed=True, allow_removed_empty_hex_dirs=True)
    if auxiliary() != auxiliary_before: raise RuntimeError('Retained auxiliary metadata changed.')
    verify_retained_lock()
    compare_reference_state(before_refs, 'after')
    for row in baseline['old_packs'] + generation['packs']:
        if sha(ROOT / row['path']) != row['sha256']:
            raise RuntimeError('Original/candidate pack bytes changed after prune.')
    print(utc() + ' main native Git post-maintenance full fsck', flush=True)
    after_fsck = command(['fsck', '--full', '--no-progress'], 'fsck-after')
    verify_namespace('after-fsck', installed=True, allow_removed_empty_hex_dirs=True)
    verify_keep_markers(journal)
    compare_reference_state(before_refs, 'after-fsck')
    before_dangling = set((OUT / 'fsck-before.stdout.txt').read_text().splitlines())
    after_dangling = set((OUT / 'fsck-after.stdout.txt').read_text().splitlines())
    if before_dangling != after_dangling:
        raise RuntimeError('Full fsck dangling-object inventory differs from original.')
    kept = [dict(row, allocated_bytes=(ROOT / row['path']).stat().st_blocks * 512) for row in journal['installed']]
    marker_allocated = sum(r['allocated_bytes'] for r in journal['keep_markers'])
    allocated_delta = sum(r['allocated_bytes'] for r in current_loose) - sum(r['allocated_bytes'] for r in kept) - marker_allocated
    conservation = {'schema': 'balloonspace-native-git-object-conservation/v1', 'completed_utc': utc(), 'pass': True,
                    'all_original_unique_object_ids': len(after_ids), 'object_id_type_size_equal_before_after': True,
                    'removed_redundant_loose_objects': len(selected), 'remaining_loose_objects': len(after_loose),
                    'old_pack_and_index_sha256_unchanged': True, 'refs_reflogs_all_indexes_worktree_admin_unchanged': True,
                    'retained_auxiliary_metadata_unchanged': True, 'gitai_marker_ids_retained': len(marker['reference_ids']),
                    'before_after_full_fsck_exit_codes': [source_fsck['exit_code'], after_fsck['exit_code']],
                    'dangling_object_report_equal': True, 'new_pack_files': kept, 'keep_markers': journal['keep_markers'],
                    'loose_allocated_bytes_before': sum(r['allocated_bytes'] for r in current_loose),
                    'new_pack_allocated_bytes': sum(r['allocated_bytes'] for r in kept),
                    'new_retention_marker_allocated_bytes': marker_allocated,
                    'native_file_allocated_footprint_reduction_bytes': allocated_delta,
                    'volume_free_bytes_before_generation': generation['free_bytes_before_generation'],
                    'volume_free_bytes_after': free(),
                    'volume_free_delta_is_not_attributed': 'Other authorized local tasks and APFS shared extents may change volume free space; native-file allocated footprint is measured separately.',
                    'prune_expiry_or_history_rewrite': False, 'independent_review': 'review/approval.json',
                    'isolated_recovery': 'conservation-proof-before-install.json'}
    write('object-conservation-after.json', conservation)
    journal['completed_utc'] = utc(); journal['pass'] = True
    write('maintenance-completed.json', journal)
    print(json.dumps({'completed': True, 'all_objects_conserved': len(after_ids), 'redundant_loose_removed': len(selected),
                      'native_allocated_footprint_reduction_bytes': allocated_delta, 'free_bytes_after': free()}), flush=True)

if __name__ == '__main__':
    main()
