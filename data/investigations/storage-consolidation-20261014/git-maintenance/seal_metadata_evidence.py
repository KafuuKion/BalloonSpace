#!/usr/bin/env python3
"""Seal final audit metadata with xz -9 and verify an actual isolated extraction."""
import datetime
import hashlib
import io
import json
import os
from pathlib import Path
import stat
import subprocess
import tarfile

ROOT = Path('~/Documents/Dev/BalloonSpace')
OUT = ROOT / 'data/investigations/storage-consolidation-20261014/git-maintenance'
ARCHIVE = OUT / 'conservation-evidence-final.tar.xz'
STAGING = OUT / 'conservation-evidence-final.tar.xz.inprogress'
RESTORED = OUT / 'restored-final-evidence'

def utc():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()

def sha(path):
    h = hashlib.sha256()
    with path.open('rb') as s:
        for data in iter(lambda: s.read(1024 * 1024), b''):
            h.update(data)
    return h.hexdigest()

def floor():
    s = os.statvfs(ROOT)
    if s.f_bavail * s.f_frsize < 10 * 1024**3:
        raise RuntimeError('Below 10GiB reserve; no archive operation proceeds.')

def main():
    if ARCHIVE.exists() or STAGING.exists() or RESTORED.exists() or (OUT / 'final-evidence-archive.json').exists():
        raise RuntimeError('Final sealing artifacts exist; no overwrite or implicit repeat.')
    for name in ['maintenance-completed.json', 'object-conservation-after.json', 'review/approval.json', 'review/post-maintenance-review.json']:
        if json.loads((OUT / name).read_text()).get('pass') is not True:
            raise RuntimeError('Required completed preservation/review receipt missing: ' + name)
    floor()
    excluded_states = {'reference-state-pre-install.json', 'reference-state-pre-prune.json',
                       'reference-state-immediately-before-prune.json', 'reference-state-after.json'}
    excluded_names = {'final-evidence-archive.json', 'archive-sealing-source-manifest.json', 'packet-metadata-manifest.json'}
    selected = []
    for p in OUT.iterdir():
        if p.is_symlink(): raise RuntimeError('Unexpected report symlink: ' + str(p))
        if p.is_file() and p.name not in excluded_states | excluded_names:
            if p.name == '.gitignore' or p.name.endswith(('.json', '.md', '.py', '.txt', '.jsonl', '.jsonl.gz')):
                selected.append(p)
    selected.extend(p for p in (OUT / 'review').iterdir() if p.is_file() and not p.is_symlink() and p.suffix in ('.json', '.md'))
    selected = sorted(selected, key=lambda p: str(p.relative_to(OUT)))
    members = []
    for p in selected:
        if p.suffix in ('.pack', '.idx', '.rev') or any(part.endswith('.git') for part in p.relative_to(OUT).parts):
            raise RuntimeError('Native repository/payload must not enter metadata packet.')
        s = p.stat()
        members.append({'path': str(p.relative_to(OUT)), 'bytes': s.st_size, 'sha256': sha(p),
                        'mode': stat.S_IMODE(s.st_mode), 'mtime_ns': s.st_mtime_ns, 'uid': s.st_uid, 'gid': s.st_gid})
    manifest = {'schema': 'balloonspace-final-native-git-audit-members/v1', 'sealed_utc': utc(),
                'member_count': len(members), 'source_member_bytes': sum(r['bytes'] for r in members),
                'native_object_payloads_included': False, 'before_only_packet_excluded': True,
                'duplicate_intermediate_reference_snapshots_excluded': sorted(excluded_states),
                'members': members}
    manifest_bytes = (json.dumps(manifest, indent=2) + '\n').encode()
    (OUT / 'archive-sealing-source-manifest.json').write_bytes(manifest_bytes)
    xz_args = ['/opt/homebrew/bin/xz', '-9', '--threads=1', '--memlimit-compress=1GiB', '--stdout']
    started = utc()
    with STAGING.open('xb') as target, (OUT / 'archive-xz.stderr.txt').open('xb') as stderr:
        process = subprocess.Popen(xz_args, stdin=subprocess.PIPE, stdout=target, stderr=stderr)
        try:
            with tarfile.open(fileobj=process.stdin, mode='w|', format=tarfile.PAX_FORMAT) as archive:
                for row, p in zip(members, selected):
                    floor()
                    tinfo = archive.gettarinfo(str(p), arcname=row['path'])
                    with p.open('rb') as source:
                        archive.addfile(tinfo, source)
                    s = p.stat()
                    if s.st_size != row['bytes'] or s.st_mtime_ns != row['mtime_ns'] or sha(p) != row['sha256']:
                        raise RuntimeError('Source receipt changed while sealing: ' + row['path'])
                tinfo = tarfile.TarInfo('manifest.json')
                tinfo.size = len(manifest_bytes); tinfo.mode = 0o644
                archive.addfile(tinfo, io.BytesIO(manifest_bytes))
            process.stdin.close()
            code = process.wait()
        except BaseException:
            process.terminate(); process.wait()
            raise
        target.flush(); os.fsync(target.fileno())
    if code: raise RuntimeError('xz failed; inprogress receipt preserved.')
    os.rename(STAGING, ARCHIVE)
    result = subprocess.run(['/opt/homebrew/bin/xz', '--test', str(ARCHIVE)], capture_output=True)
    (OUT / 'archive-xz-test.stdout.txt').write_bytes(result.stdout)
    (OUT / 'archive-xz-test.stderr.txt').write_bytes(result.stderr)
    if result.returncode: raise RuntimeError('xz integrity test failed.')
    floor()
    RESTORED.mkdir()
    expected = {r['path']: r for r in members}
    observed = set(); restored = []
    with tarfile.open(ARCHIVE, mode='r|xz') as archive:
        for member in archive:
            relative = Path(member.name)
            if not member.isfile() or relative.is_absolute() or '..' in relative.parts:
                raise RuntimeError('Unexpected unsafe archive member.')
            if member.name in observed: raise RuntimeError('Duplicate archive member.')
            observed.add(member.name)
            target = RESTORED / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            source = archive.extractfile(member)
            with target.open('xb') as output:
                for data in iter(lambda: source.read(1024 * 1024), b''):
                    output.write(data)
            if member.name == 'manifest.json':
                if target.read_bytes() != manifest_bytes: raise RuntimeError('Extracted manifest bytes differ.')
            else:
                row = expected.get(member.name)
                if row is None or target.stat().st_size != row['bytes'] or sha(target) != row['sha256']:
                    raise RuntimeError('Actual restored member content differs: ' + member.name)
                os.chmod(target, row['mode'])
                os.utime(target, ns=(row['mtime_ns'], row['mtime_ns']))
                s = target.stat()
                if stat.S_IMODE(s.st_mode) != row['mode'] or s.st_mtime_ns != row['mtime_ns']:
                    raise RuntimeError('Restored mode/mtime differ.')
                restored.append({'path': member.name, 'bytes': s.st_size, 'sha256': sha(target), 'mode': row['mode'], 'mtime_ns': row['mtime_ns']})
    if observed != set(expected) | {'manifest.json'}:
        raise RuntimeError('Archive member set differs from complete inventory.')
    for row, p in zip(members, selected):
        if sha(p) != row['sha256']: raise RuntimeError('Frozen source changed before final seal receipt.')
    receipt = {'schema': 'balloonspace-final-native-git-evidence-archive/v1', 'started_utc': started, 'completed_utc': utc(),
               'pass': True, 'archive_path': str(ARCHIVE.relative_to(ROOT)), 'archive_sha256': sha(ARCHIVE),
               'archive_bytes': ARCHIVE.stat().st_size, 'compression_command': xz_args, 'xz_exit_code': code,
               'xz_test_exit_code': result.returncode, 'manifest_path': 'archive-sealing-source-manifest.json',
               'manifest_sha256': hashlib.sha256(manifest_bytes).hexdigest(), 'full_member_inventory': manifest,
               'actual_restoration': {'path': str(RESTORED.relative_to(ROOT)), 'pass': True,
                   'exact_member_set_and_sha256_bytes': True, 'member_modes_and_mtime_ns_equal': True,
                   'manifest_bytes_equal': True, 'restored_members': restored},
               'native_object_payloads_included': False, 'native_objects_remain_in_protected_local_packs': True,
               'before_only_packet': 'packet-metadata/ remains frozen, separate and excluded',
               'external_receipt_not_inside_archive': 'This receipt is created after sealing and intentionally excluded to avoid a self-referential archive hash.'}
    (OUT / 'final-evidence-archive.json').write_text(json.dumps(receipt, indent=2) + '\n')
    print(json.dumps({'pass': True, 'archive_path': receipt['archive_path'], 'sha256': receipt['archive_sha256'],
                      'archive_bytes': receipt['archive_bytes'], 'members': len(members), 'actual_restoration_pass': True}), flush=True)

if __name__ == '__main__':
    main()
