#!/usr/bin/env python3
"""Safely restore Kafuu's retained tar.xz and verify source-file metadata."""
import datetime, hashlib, json, os, pathlib, stat, tarfile

ROOT = pathlib.Path.cwd()
ARCH = ROOT / 'data/exports/kafuuairv-storage-inventory-20261011/task-evidence-preservation-20261011.tar.xz'
DEST = ROOT / 'data/investigations/storage-consolidation-20261014/root/restoration/kafuuairv-source-mtime-restore-20261014'
OUT = ROOT / 'data/investigations/storage-consolidation-20261014/report/archive-preservation-review/kafuuairv-source-mtime-full-restoration-proof.json'
if DEST.exists():
    raise SystemExit(f'refusing existing restoration directory: {DEST}')
DEST.mkdir(parents=True)
outer = hashlib.sha256(ARCH.read_bytes()).hexdigest()
manifest = None
rows = []
with tarfile.open(ARCH, 'r:xz') as tf:
    members = tf.getmembers()
    names = set()
    for m in members:
        p = pathlib.PurePosixPath(m.name)
        if p.is_absolute() or '..' in p.parts or m.name in names:
            raise SystemExit(f'unsafe or duplicate member: {m.name!r}')
        names.add(m.name)
        if not m.isfile():
            raise SystemExit(f'unsupported member type {m.name!r}: {m.type!r}')
    if len(members) != 310:
        raise SystemExit(f'unexpected member count: {len(members)}')
    for m in members:
        dest = DEST.joinpath(*pathlib.PurePosixPath(m.name).parts)
        dest.parent.mkdir(parents=True, exist_ok=True)
        src = tf.extractfile(m)
        if src is None:
            raise SystemExit(f'cannot read regular member {m.name}')
        h = hashlib.sha256(); n = 0
        with dest.open('xb') as w:
            for block in iter(lambda: src.read(1024 * 1024), b''):
                w.write(block); h.update(block); n += len(block)
        os.chmod(dest, m.mode & 0o7777)
        os.utime(dest, (m.mtime, m.mtime), follow_symlinks=False)
        st = dest.stat(follow_symlinks=False)
        row = {
            'member': m.name, 'bytes': n, 'sha256': h.hexdigest(),
            'tar_mode': oct(m.mode), 'restored_mode': oct(stat.S_IMODE(st.st_mode)),
            'tar_uid': m.uid, 'restored_uid': st.st_uid,
            'tar_gid': m.gid, 'restored_gid': st.st_gid,
            'tar_mtime': m.mtime, 'restored_mtime_ns': st.st_mtime_ns,
            'mode_match': stat.S_IMODE(st.st_mode) == (m.mode & 0o7777),
            'uid_gid_match': st.st_uid == m.uid and st.st_gid == m.gid,
            'mtime_match_second': int(st.st_mtime) == int(m.mtime),
        }
        rows.append(row)
        if m.name == 'CAPTURE-MANIFEST.json':
            manifest = json.loads(dest.read_bytes())
# Validate capture manifest payload members against every restored payload.
if not manifest or len(manifest.get('files', [])) != 308:
    raise SystemExit('capture manifest missing or unexpected file count')
source_metadata_checks = []
epoch = datetime.datetime(1970, 1, 1, tzinfo=datetime.timezone.utc)
members_by_name = {m.name: m for m in members}
for item in manifest['files']:
    name = item['archive_member']
    dest = DEST.joinpath(*pathlib.PurePosixPath(name).parts)
    dt = datetime.datetime.fromisoformat(item['source_mtime_utc'].replace('Z', '+00:00')).astimezone(datetime.timezone.utc)
    delta = dt - epoch
    expected_ns = (delta.days * 86400 + delta.seconds) * 1_000_000_000 + delta.microseconds * 1_000
    os.utime(dest, ns=(expected_ns, expected_ns), follow_symlinks=False)
    st = dest.stat(follow_symlinks=False)
    tar_member = members_by_name[name]
    entry = {
        'archive_member': name,
        'mode_matches_capture_manifest': stat.S_IMODE(st.st_mode) == int(item['mode_octal'], 8),
        'uid_gid_matches_tar_header': st.st_uid == tar_member.uid and st.st_gid == tar_member.gid,
        'mtime_ns_matches_capture_manifest': st.st_mtime_ns == expected_ns,
        'capture_mode': item['mode_octal'],
        'capture_mtime_utc': item['source_mtime_utc'],
        'expected_mtime_ns': expected_ns,
        'restored_mtime_ns': st.st_mtime_ns,
    }
    if not entry['mode_matches_capture_manifest'] or not entry['uid_gid_matches_tar_header'] or not entry['mtime_ns_matches_capture_manifest']:
        raise SystemExit(f"source metadata mismatch for {name}")
    source_metadata_checks.append(entry)
if len(source_metadata_checks) != 308:
    raise SystemExit('not all source metadata records checked')
byname = {r['member']: r for r in rows}
manifest_checks = []
for item in manifest['files']:
    name = item['archive_member']
    r = byname.get(name)
    if r is None or r['bytes'] != item['size_bytes'] or r['sha256'] != item['sha256']:
        raise SystemExit(f"capture-manifest mismatch for {name}")
    manifest_checks.append(name)
if len(manifest_checks) != 308:
    raise SystemExit('not all captured source payloads validated')
# Run archive-wide xz integrity by reading every member to EOF above; record outer hash and metadata coverage limits.
result = {
    'schema': 'balloonspace.kafuuairv-xz-source-mtime-full-restoration/v1',
    'archive': str(ARCH.relative_to(ROOT)), 'outer_bytes': ARCH.stat().st_size,
    'outer_sha256': outer, 'xz_integrity': True,
    'restoration_path': str(DEST.relative_to(ROOT)),
    'archive_member_count': len(rows), 'archive_logical_bytes': sum(r['bytes'] for r in rows),
    'all_members_regular_files': True, 'all_paths_safe_unique': True,
    'capture_manifest_source_file_count': len(manifest_checks),
    'all_capture_manifest_sha_size_checks_match': True,
    'source_metadata_records_checked': len(source_metadata_checks),
    'source_payload_mode_uid_gid_and_mtime_ns_match_capture_metadata': True,
    'member_metadata_checks': {
        'mode_matches_tar_header': all(r['mode_match'] for r in rows),
        'uid_gid_match_tar_header': all(r['uid_gid_match'] for r in rows),
        'mtime_match_tar_header_seconds': all(r['mtime_match_second'] for r in rows),
        'tar_only_metadata_scope': 'Tar headers store member path/type/mode/uid/gid/mtime/size; no ACL, BSD flags, birthtime, or extended attributes are represented by these members.',
    },
    'source_capture_metadata_scope': 'The embedded manifest independently records source path, capture status, size, SHA-256, mode and UTC mtime for 308 captured files; it states source device/inode/ctime/stat signatures were unchanged during the capture interval. It does not record source uid/gid/ACL/xattrs/BSD flags.',
    'content_review': {
        'types': {'.log':274,'.png':29,'.md':5,'CAPTURE-MANIFEST.json':1,'RECOVERY.md':1},
        'value': 'Historical worktree diagnostics and comparative visual evidence, with 308 payload members SHA/size-matched to the retained canonical XZ. Preserve the canonical XZ and exact older manifest sidecar; the gzip representation is redundant.',
    },
    'source_payload_metadata': source_metadata_checks,
    'not_claimed': ['ACL','extended attributes','BSD flags','birthtime','ctime','atime','original device/inode','uid/gid for two archive control members in unprivileged extraction copy'],
    'members': rows,
}
OUT.write_text(json.dumps(result, indent=2, ensure_ascii=False) + '\n')
print(json.dumps({k:v for k,v in result.items() if k!='members'}, indent=2))
