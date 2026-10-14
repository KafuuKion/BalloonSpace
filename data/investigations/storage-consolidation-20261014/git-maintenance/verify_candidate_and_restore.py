#!/usr/bin/env python3
"""Verify every packed object and recover into an independent native Git store."""
import hashlib
import json
import os
from pathlib import Path
import re
import runpy
import subprocess

ROOT = Path('~/Documents/Dev/BalloonSpace')
OUT = ROOT / 'data/investigations/storage-consolidation-20261014/git-maintenance'
M = runpy.run_path(str(OUT / 'inventory_and_pack.py'), run_name='conservation_helpers')
utc = M['utc']; sha = M['sha']; state = M['state']
ENV = dict(M['ENV'], GIT_NO_REPLACE_OBJECTS='1', GIT_NO_LAZY_FETCH='1')
GIT = ['/usr/bin/git', '-c', 'gc.auto=0', '-c', 'maintenance.auto=false', '-c', 'pack.threads=1', '-c', 'core.deltaBaseCacheLimit=64m', '--no-optional-locks', '-C', str(ROOT)]

def write(name, value):
    (OUT / name).write_text(json.dumps(value, indent=2) + '\n')

def execute(command, prefix, env=ENV, stdin=None):
    started = utc()
    with (OUT / (prefix + '.stdout.txt')).open('wb') as stdout, (OUT / (prefix + '.stderr.txt')).open('wb') as stderr:
        r = subprocess.run(command, input=stdin, stdout=stdout, stderr=stderr, env=env)
    receipt = {'command': command, 'started_utc': started, 'completed_utc': utc(), 'exit_code': r.returncode,
               'stdout_bytes': (OUT / (prefix + '.stdout.txt')).stat().st_size, 'stderr_bytes': (OUT / (prefix + '.stderr.txt')).stat().st_size}
    write(prefix + '.json', receipt)
    if r.returncode:
        raise RuntimeError(f'{prefix} failed; source retained: ' + (OUT / (prefix + '.stderr.txt')).read_text()[:2000])
    return receipt

def metadata(command, ids, env=ENV):
    result = subprocess.run(command + ['cat-file', '--batch-check=%(objectname) %(objecttype) %(objectsize)'], input=('\n'.join(ids) + '\n').encode(), capture_output=True, env=env, check=True)
    return result.stdout

def object_content_sha(command, oid, env):
    process = subprocess.Popen(command + ['cat-file', 'blob', oid], stdout=subprocess.PIPE, stderr=subprocess.PIPE, env=env)
    h = hashlib.sha256(); length = 0
    while True:
        data = process.stdout.read(1024 * 1024)
        if not data: break
        h.update(data); length += len(data)
    error = process.stderr.read(); code = process.wait()
    if code: raise RuntimeError(error.decode(errors='replace'))
    return {'object_id': oid, 'bytes': length, 'sha256': h.hexdigest()}

def main():
    generation = json.loads((OUT / 'pack-generation-attempt-02.json').read_text())
    if generation.get('exit_code') != 0 or generation['status'] != 'generated':
        raise RuntimeError('Successful candidate generation required.')
    if (OUT / 'conservation-proof-before-install.json').exists():
        raise RuntimeError('Proof receipt exists; inspect before rerunning.')
    if os.statvfs(ROOT).f_bavail * os.statvfs(ROOT).f_frsize < 10 * 1024**3:
        raise RuntimeError('Below10GiBfloor.')
    selected = set((OUT / 'selected-loose-ids.txt').read_text().splitlines())
    all_ids = (OUT / 'all-object-ids-before.txt').read_text().splitlines()
    source_metadata = {parts[0]: (parts[1], int(parts[2])) for line in (OUT / 'all-object-metadata-before.txt').read_text().splitlines() if (parts := line.split())}
    packs = [ROOT / row['path'] for row in generation['packs'] if row['path'].endswith('.pack')]
    candidate_metadata = {}
    verifications = []
    for number, pack in enumerate(packs, 1):
        print(f'{utc()} full candidate verification {number}/{len(packs)}', flush=True)
        index_prefix = f'candidate-{number:02d}-index-pack-verify'
        verify_prefix = f'candidate-{number:02d}-verify-pack'
        index_command = GIT + ['index-pack', '--threads=1', '--verify', '--strict', str(pack)]
        verify_command = GIT + ['verify-pack', '-v', str(pack.with_suffix('.idx'))]
        # Preserve successful full verification receipts from the first parser
        # attempt. Reuse only the exact commands and unchanged sealed pack bytes.
        for artifact in generation['packs']:
            if sha(ROOT / artifact['path']) != artifact['sha256']:
                raise RuntimeError('Sealed candidate bytes changed.')
        if (OUT / (index_prefix + '.json')).exists():
            index_receipt = json.loads((OUT / (index_prefix + '.json')).read_text())
            verify_receipt = json.loads((OUT / (verify_prefix + '.json')).read_text())
            if index_receipt['command'] != index_command or verify_receipt['command'] != verify_command or index_receipt['exit_code'] or verify_receipt['exit_code']:
                raise RuntimeError('Existing verification receipts do not match successful exact commands.')
        else:
            index_receipt = execute(index_command, index_prefix)
            verify_receipt = execute(verify_command, verify_prefix)
        for line in (OUT / f'candidate-{number:02d}-verify-pack.stdout.txt').read_text().splitlines():
            fields = line.split()
            if fields and re.fullmatch('[0-9a-f]{40}', fields[0]):
                if fields[0] in candidate_metadata: raise RuntimeError('Duplicate candidate object ID.')
                # For a deltified entry verify-pack reports the delta stream's
                # size, not the expanded object's size. Cat-file in the isolated
                # pack-only store below is the authoritative logical-size check.
                candidate_metadata[fields[0]] = (fields[1], int(fields[2]) if len(fields) == 5 else None)
        verifications.append({'pack': str(pack.relative_to(ROOT)), 'index_pack': index_receipt, 'verify_pack': verify_receipt})
    if set(candidate_metadata) != selected:
        raise RuntimeError('Candidate object IDs differ from exact selected loose IDs.')
    mismatches = [oid for oid, value in candidate_metadata.items() if value[0] != source_metadata[oid][0] or (value[1] is not None and value[1] != source_metadata[oid][1])]
    if mismatches: raise RuntimeError(f'Candidate type/size mismatch: {mismatches[:10]}')
    old = json.loads((OUT / 'inventory-before.json').read_text())['old_packs']
    for row in old:
        if sha(ROOT / row['path']) != row['sha256']:
            raise RuntimeError('Old pack or index bytes changed.')
    isolated = OUT / 'isolated-recovery.git'
    isolated_env = dict(ENV, GIT_CONFIG_NOSYSTEM='1', GIT_CONFIG_GLOBAL='/dev/null')
    for key in list(isolated_env):
        if key.startswith('GIT_TRACE'): isolated_env.pop(key)
    init_command = ['/usr/bin/git', '-c', 'gc.auto=0', '-c', 'maintenance.auto=false', 'init', '--bare', '--object-format=sha1', str(isolated)]
    if (OUT / 'isolated-init.json').exists():
        prior_init = json.loads((OUT / 'isolated-init.json').read_text())
        if prior_init['exit_code'] or prior_init['command'] != init_command or not (isolated / 'config').is_file():
            raise RuntimeError('Existing isolated initialization differs from successful intended command.')
        if any(p.is_file() or p.is_symlink() for p in (isolated / 'refs').rglob('*')) or (OUT / 'isolated-restore-refs.json').exists():
            raise RuntimeError('Isolated recovery is no longer pristine; inspect before restarting.')
    else:
        execute(init_command, 'isolated-init', env=isolated_env)
    link_records = []
    sources = [ROOT / row['path'] for row in old if row['path'].endswith(('.idx', '.pack'))] + [ROOT / row['path'] for row in generation['packs'] if row['path'].endswith(('.idx', '.pack'))]
    for source in sources:
        target = isolated / 'objects/pack' / source.name
        if target.exists():
            if target.stat().st_ino != source.stat().st_ino or target.stat().st_dev != source.stat().st_dev:
                raise RuntimeError('Existing isolated pack link differs; no overwrite.')
        else:
            os.link(source, target)
        a = source.stat(); b = target.stat()
        if a.st_dev != b.st_dev or a.st_ino != b.st_ino:
            raise RuntimeError('Recovery pack not same immutable inode.')
        link_records.append({'source': str(source.relative_to(ROOT)), 'recovery_path': str(target.relative_to(ROOT)), 'bytes': a.st_size, 'sha256': sha(source), 'inode': a.st_ino, 'device': a.st_dev})
    if (isolated / 'objects/info/alternates').exists():
        raise RuntimeError('Recovery must have no alternates.')
    isolated_command = ['/usr/bin/git', '-c', 'gc.auto=0', '-c', 'maintenance.auto=false', '-c', 'pack.threads=1', '-c', 'core.deltaBaseCacheLimit=64m', '--git-dir=' + str(isolated)]
    before = json.loads((OUT / 'reference-state-before.json').read_text())
    ref_updates = []
    for line in before['refs_text'].splitlines():
        name, oid, kind = line.split()
        ref_updates.append(f'create {name} {oid}')
    execute(isolated_command + ['update-ref', '--stdin'], 'isolated-restore-refs', env=isolated_env, stdin=('\n'.join(ref_updates) + '\n').encode())
    head = (ROOT / '.git/HEAD').read_text().strip()
    if head.startswith('ref: '):
        execute(isolated_command + ['symbolic-ref', 'HEAD', head[5:]], 'isolated-restore-head', env=isolated_env)
    else:
        (isolated / 'HEAD').write_text(head + '\n')
    recovered = metadata(isolated_command, all_ids, isolated_env)
    (OUT / 'all-object-metadata-isolated-restored.txt').write_bytes(recovered)
    expected = ('\n'.join(f'{oid} {source_metadata[oid][0]} {source_metadata[oid][1]}' for oid in all_ids) + '\n').encode()
    if recovered != expected: raise RuntimeError('Isolated object type/size/ID list differs from all original objects.')
    (OUT / 'candidate-object-metadata-verified.txt').write_text('\n'.join(f'{oid} {source_metadata[oid][0]} {source_metadata[oid][1]}' for oid in sorted(selected)) + '\n')
    recovered_refs = subprocess.run(isolated_command + ['for-each-ref', '--format=%(refname) %(objectname) %(objecttype)'], capture_output=True, env=isolated_env, check=True).stdout.decode()
    if recovered_refs != before['refs_text']: raise RuntimeError('Isolated reference IDs differ.')
    dependencies = set(before['reflog_object_ids'])
    for index in before['index_references']: dependencies.update(index['object_ids'])
    markers = json.loads((OUT / 'gitai-indirect-references-before.json').read_text())
    dependencies.update(markers['reference_ids'])
    missing = sorted(dependencies - set(all_ids))
    if missing: raise RuntimeError(f'Reference/index/GitAI dependencies absent in source: {missing[:10]}')
    print(f'{utc()} independent-store full fsck', flush=True)
    recovered_fsck = execute(isolated_command + ['fsck', '--full', '--no-progress'], 'isolated-restored-fsck', env=isolated_env)
    sample_oid = subprocess.run(GIT + ['rev-parse', 'HEAD:Package.swift'], capture_output=True, env=ENV, check=True).stdout.decode().strip()
    sample_path = OUT / 'isolated-restored-Package.swift'
    with sample_path.open('wb') as target:
        subprocess.run(isolated_command + ['cat-file', 'blob', sample_oid], stdout=target, env=isolated_env, check=True)
    samples = []
    old_blob = [oid for oid in all_ids if oid not in selected and source_metadata[oid][0] == 'blob']
    for oid in [sample_oid] + old_blob:
        source_content = object_content_sha(GIT, oid, ENV)
        restored_content = object_content_sha(isolated_command, oid, isolated_env)
        if source_content != restored_content:
            raise RuntimeError('Actual restored blob content mismatch.')
        samples.append({'source': source_content, 'isolated_restored': restored_content, 'materialized_file': str(sample_path.relative_to(ROOT)) if oid == sample_oid else 'streamed; no large payload copy'})
    fresh = state()
    if {k: v for k, v in before.items() if k != 'captured_utc'} != {k: v for k, v in fresh.items() if k != 'captured_utc'}:
        raise RuntimeError('Paused source reference/index/admin state changed.')
    source_fsck = json.loads((OUT / 'fsck-before.json').read_text())
    if source_fsck['exit_code'] != 0: raise RuntimeError('Source full fsck failed.')
    proof = {'schema': 'balloonspace-native-git-conservation-proof/v1', 'completed_utc': utc(),
             'all_original_unique_objects': len(all_ids), 'exact_selected_loose_ids': len(selected),
             'candidate_object_ids_types_sizes_equal': True, 'native_full_content_id_verification': verifications,
             'old_pack_and_index_bytes_unchanged': True, 'isolated_pack_hardlinks': link_records,
             'isolated_store_has_no_alternates': True, 'isolated_all_object_metadata_exact': True,
             'isolated_refs_exact': True, 'restored_reference_index_gitai_dependency_count': len(dependencies),
             'restored_gitai_marker_count': len(markers['reference_ids']), 'isolated_full_fsck': recovered_fsck,
             'actual_blob_restoration_samples': samples, 'source_ref_reflog_index_admin_state_unchanged': True,
             'source_full_fsck_exit': source_fsck['exit_code'], 'source_loose_cleanup_performed': False,
             'generation_failure_preserved': 'pack-generation.json', 'pass': True}
    proof['delta_stream_size_parser_correction'] = 'verification-parser-attempt01.json'
    write('conservation-proof-before-install.json', proof)
    print(json.dumps({'proof_pass': True, 'all_objects_recovered': len(all_ids), 'candidate_objects': len(selected), 'cleanup_performed': False}), flush=True)

if __name__ == '__main__':
    main()
