#!/usr/bin/env python3
"""Read-only complete post-maintenance value, metadata and scope checks."""
import collections
import csv
import hashlib
import json
import os
from pathlib import Path
import stat

import cow_dedup as cow


def main():
    root = cow.PROJECT
    out = cow.EVIDENCE
    plan_bytes = (out / 'plan.json').read_bytes()
    plan = json.loads(plan_bytes)
    lines = [json.loads(s) for s in (out / 'apply-journal.jsonl').read_text().splitlines() if s]
    events = collections.Counter(r['status'] for r in lines)
    complete = {r['target']: r for r in lines if r['status'] == 'complete'}
    retired = {r['target'] for r in lines if r['status'] == 'redundant_original_retired'}
    expected = {t['path'] for g in plan['groups'] for t in g['targets']}
    errors = []
    if set(complete) != expected or retired != expected:
        errors.append('journal target set differs from reviewed plan')
    if events != {'intent': len(expected), 'complete': len(expected), 'redundant_original_retired': len(expected)}:
        errors.append('unexpected journal event counts')
    verified_sources = 0
    verified_targets = 0
    with (out / 'post-content-verification.jsonl').open('w') as report:
        for group in plan['groups']:
            for role, copies in [('source', [group['source']]), ('target', group['targets'])]:
                for item in copies:
                    fd = cow.regular_fd(root / item['path'])
                    try:
                        metadata = cow.metadata_fd(fd)
                        digest = cow.sha_fd(fd)
                        value_match = digest == group['sha256'] == Path(item['path']).name
                        if role == 'target':
                            receipt = complete[item['path']]
                            metadata_match = cow.preserved_metadata(metadata) == cow.preserved_metadata(receipt['before'])
                            inode_changed = metadata['inode'] != receipt['before']['inode']
                            independent_inode = metadata['inode'] != group['source']['metadata']['inode']
                            if not inode_changed or not independent_inode:
                                errors.append('target inode independence failed: ' + item['path'])
                            verified_targets += 1
                        else:
                            metadata_match = cow.stable_identity(metadata) == cow.stable_identity(item['metadata'])
                            verified_sources += 1
                        if not value_match or not metadata_match:
                            errors.append('value/metadata mismatch: ' + item['path'])
                        report.write(json.dumps({'role': role, 'path': item['path'], 'sha256': digest,
                                                 'value_match': value_match, 'metadata_match': metadata_match,
                                                 'metadata': metadata}, sort_keys=True) + '\n')
                    finally:
                        os.close(fd)
            if verified_sources % 500 == 0:
                print(json.dumps({'verified_sources': verified_sources, 'verified_targets': verified_targets}), flush=True)

    controls_before = {r['path']: r for r in json.loads((out / 'controls-before.json').read_text())}
    controls_after = {}
    paths_after = []
    group_totals = {}
    nonregular = []
    for base, directories, files in os.walk(cow.AI, followlinks=False):
        for d in list(directories):
            if (Path(base) / d).is_symlink():
                nonregular.append(cow.relative(Path(base) / d))
                directories.remove(d)
        for name in files:
            p = Path(base) / name
            s = p.lstat()
            if not stat.S_ISREG(s.st_mode):
                nonregular.append(cow.relative(p))
                continue
            record = {'path': cow.relative(p), 'size': s.st_size, 'mode': s.st_mode,
                      'uid': s.st_uid, 'gid': s.st_gid, 'mtime_ns': s.st_mtime_ns,
                      'flags': s.st_flags}
            group = p.relative_to(cow.AI).parts[0]
            totals = group_totals.setdefault(group, {'paths': 0, 'logical_bytes': 0, 'allocated_sum_bytes': 0})
            totals['paths'] += 1
            totals['logical_bytes'] += s.st_size
            totals['allocated_sum_bytes'] += s.st_blocks * 512
            if Path(base).name == 'blobs':
                paths_after.append(record)
            else:
                h = hashlib.sha256()
                with p.open('rb') as f:
                    while data := f.read(1024 * 1024):
                        h.update(data)
                record['sha256'] = h.hexdigest()
                controls_after[record['path']] = record
    with (out / 'all-blob-paths-after.csv').open('w', newline='') as f:
        writer = csv.DictWriter(f, fieldnames=list(paths_after[0]))
        writer.writeheader()
        writer.writerows(paths_after)
    (out / 'controls-after.json').write_text(json.dumps(list(controls_after.values()), indent=2) + '\n')
    controls_equal = controls_after == controls_before
    if not controls_equal:
        errors.append('control path/value/metadata set changed')
    with (out / 'all-blob-paths-before.csv').open(newline='') as f:
        before = list(csv.DictReader(f))
    def normalize(rows):
        return {r['path']: {k: str(v) for k, v in r.items()} for r in rows}
    all_blob_paths_metadata_equal = normalize(before) == normalize(paths_after)
    if not all_blob_paths_metadata_equal:
        errors.append('full blob path set or preserved filesystem metadata changed')
    staged = list((out / 'clone-staging').iterdir())
    if staged:
        errors.append('unresolved staged originals remain')
    metadata = {'schema': 'balloonspace-gitai-storage-metadata/v2', 'phase': 'after-cow',
                'measured_utc': cow.now(), 'groups': group_totals, 'blob_paths': len(paths_after),
                'control_paths': len(controls_after), 'symlinks_or_nonregular_paths': nonregular,
                'payload_interpretation': False, 'controls_hashed_opaque': True,
                'free_bytes': cow.free_bytes()}
    (out / 'metadata-after.json').write_text(json.dumps(metadata, indent=2) + '\n')
    result = {'schema': 'balloonspace-gitai-cow-verification/v1', 'verified_utc': cow.now(),
              'plan_sha256': hashlib.sha256(plan_bytes).hexdigest(), 'journal_events': dict(events),
              'verified_source_paths': verified_sources, 'verified_target_paths': verified_targets,
              'all_planned_payload_sha256_match': not any('value/metadata' in e for e in errors),
              'all_target_metadata_preserved': not any('value/metadata' in e for e in errors),
              'all_blob_path_sets_and_basic_metadata_equal': all_blob_paths_metadata_equal,
              'all_controls_bytes_paths_and_metadata_equal': controls_equal,
              'control_paths_verified': len(controls_after), 'total_blob_paths_preserved': len(paths_after),
              'all_target_inodes_independent': not any('inode independence' in e for e in errors),
              'unresolved_original_staging_files': len(staged), 'errors': errors,
              'free_bytes': cow.free_bytes(), 'passed': not errors,
              'actual_physical_reclaimed_bytes': None,
              'physical_savings_limitation': 'Native clone success proves COW sharing; per-file st_blocks, APFS snapshots and parallel disk activity do not quantify uniquely reclaimed extents.'}
    (out / 'verification-summary.json').write_text(json.dumps(result, indent=2) + '\n')
    print(json.dumps(result))
    if errors:
        raise SystemExit(1)


if __name__ == '__main__':
    main()
