#!/usr/bin/env python3
"""Read-only project worktree history identities, tree metadata and exact divergence."""
import collections
import datetime
import gzip
import hashlib
import json
import os
from pathlib import Path
import subprocess

ROOT = Path('~/Documents/Dev/BalloonSpace')
OUT = ROOT / 'data/investigations/storage-consolidation-20261014/worktree-lifecycle'
BASELINES = {'integrated_product_60999dd': '60999dd899895ab5674b3ca09ff5ef4f73304ab4',
             'root_afc8c31': 'afc8c31be3cf166845c12ae7e6e1caac813c9fd8'}
ENV = dict(os.environ, GIT_OPTIONAL_LOCKS='0', GIT_NO_REPLACE_OBJECTS='1', GIT_NO_LAZY_FETCH='1')
for k in ['GIT_DIR', 'GIT_COMMON_DIR', 'GIT_OBJECT_DIRECTORY', 'GIT_ALTERNATE_OBJECT_DIRECTORIES', 'GIT_INDEX_FILE', 'GIT_WORK_TREE']:
    ENV.pop(k, None)
GIT = ['/usr/bin/git', '-c', 'gc.auto=0', '-c', 'maintenance.auto=false', '--no-optional-locks', '-C', str(ROOT)]

def utc():
    return datetime.datetime.now(datetime.timezone.utc).isoformat()

def run(args, allowed=(0,)):
    r = subprocess.run(GIT + args, capture_output=True, env=ENV)
    if r.returncode not in allowed:
        raise RuntimeError(str(args) + ': ' + r.stderr.decode(errors='replace'))
    return r.stdout

def sha(data):
    return hashlib.sha256(data).hexdigest()

def parse_registrations(data):
    result = []
    for block in data.decode().strip().split('\n\n'):
        row = {}
        for line in block.splitlines():
            k, _, v = line.partition(' ')
            row[k] = v if v else True
        result.append(row)
    return result

def product_bucket(path):
    parts = Path(path).parts
    if any(part.startswith('.build') for part in parts) or parts[0] in ['build', 'local-builds', 'local-runtime'] or path.startswith('data/build-cache/'):
        return 'tracked_build_or_runtime_path'
    if any(part.endswith('.app') for part in parts) or path.endswith(('.o', '.dylib', '.swiftmodule', '.swiftinterface', '.dia', '.pcm')):
        return 'tracked_build_product_extension'
    if parts[0] == '__deprecated': return 'tracked_deprecated_preservation'
    if parts[0] in ['Sources', 'Tests', 'scripts'] or path in ['Package.swift', 'Package.resolved']:
        return 'source_tests_tools'
    if parts[0] in ['docs', 'data', 'exports'] or path.endswith('.md'):
        return 'documentation_or_evidence'
    return 'other_tracked'

def main():
    if (OUT / 'history-summary.json').exists():
        raise RuntimeError('History receipt exists; no frozen evidence overwrite.')
    raw = run(['worktree', 'list', '--porcelain'])
    (OUT / 'registrations-history-before.txt').write_bytes(raw)
    registrations = parse_registrations(raw)
    head_snapshot = run(['rev-parse', 'HEAD']).decode().strip()
    records = []
    object_occurrences = collections.defaultdict(list)
    for number, row in enumerate(registrations):
        path = Path(row['worktree']); head = row.get('HEAD')
        identity = f'{number:02d}-' + hashlib.sha256(str(path).encode()).hexdigest()[:12]
        target = OUT / 'history' / identity; target.mkdir(parents=True)
        r = {'identity': identity, 'path': str(path), 'registration': row, 'exists': path.is_dir(), 'comparisons': {}}
        if not head:
            r['history_error'] = 'No HEAD in registration'; records.append(r); continue
        for label, baseline in BASELINES.items():
            newer = run(['rev-list', baseline + '..' + head]); behind = run(['rev-list', head + '..' + baseline])
            graph = run(['rev-list', '--left-right', '--cherry-mark', '--no-merges', baseline + '...' + head])
            merge = run(['merge-base', baseline, head], allowed=(0, 1))
            changes = run(['diff', '--name-status', '-z', baseline, head])
            for name, data in [('commits-outside', newer), ('commits-baseline-only', behind), ('cherry-mark-nonmerge', graph), ('changed-paths', changes)]:
                (target / (label + '-' + name + ('.bin' if name == 'changed-paths' else '.txt'))).write_bytes(data)
            lines = graph.decode().splitlines()
            r['comparisons'][label] = {'baseline': baseline, 'head_commits_outside_baseline': len(newer.splitlines()),
                'baseline_commits_outside_head': len(behind.splitlines()), 'head_outside_commit_ids': newer.decode().splitlines(),
                'baseline_only_commit_ids': behind.decode().splitlines(), 'merge_base': merge.decode().strip() or None,
                'nonmerge_patch_equivalent_count_both_sides': sum(x.startswith('=') for x in lines),
                'head_nonmerge_unmatched_count': sum(x.startswith('>') for x in lines),
                'baseline_nonmerge_unmatched_count': sum(x.startswith('<') for x in lines),
                'changed_path_raw_sha256': sha(changes), 'outside_ids_sha256': sha(newer)}
        tree = run(['ls-tree', '-r', '-l', '-z', head])
        buckets = collections.defaultdict(lambda: {'files': 0, 'logical_object_bytes': 0})
        with gzip.open(target / 'head-tree-object-metadata.jsonl.gz', 'wt') as output:
            for entry in tree.split(b'\0'):
                if not entry: continue
                fields, name = entry.split(b'\t', 1)
                mode, kind, oid, size = fields.split()
                tree_path = os.fsdecode(name)
                value = {'path': tree_path, 'mode': mode.decode(), 'type': kind.decode(), 'object_id': oid.decode(),
                         'logical_object_bytes': None if size == b'-' else int(size), 'bucket': product_bucket(tree_path)}
                output.write(json.dumps(value, separators=(',', ':'), ensure_ascii=True) + '\n')
                if kind == b'blob':
                    bucket = buckets[value['bucket']]; bucket['files'] += 1; bucket['logical_object_bytes'] += int(size)
                    object_occurrences[oid.decode()].append({'worktree': identity, 'path': tree_path, 'logical_object_bytes': int(size)})
        r['head_tree_buckets'] = dict(buckets)
        r['head_tree_raw_sha256'] = sha(tree)
        (target / 'history.json').write_text(json.dumps(r, indent=2) + '\n')
        records.append(r)
        print(json.dumps({'completed': number + 1, 'of': len(registrations), 'path': str(path), 'outside_product': r['comparisons']['integrated_product_60999dd']['head_commits_outside_baseline'], 'outside_root': r['comparisons']['root_afc8c31']['head_commits_outside_baseline']}), flush=True)
    duplicate_rows = []
    for oid, occurrences in object_occurrences.items():
        if len({r['worktree'] for r in occurrences}) > 1:
            duplicate_rows.append({'object_id': oid, 'logical_object_bytes': occurrences[0]['logical_object_bytes'], 'occurrences': occurrences,
                                   'additional_tracked_occurrence_bytes': (len(occurrences) - 1) * occurrences[0]['logical_object_bytes']})
    with gzip.open(OUT / 'cross-worktree-head-blob-duplicates.jsonl.gz', 'wt') as output:
        for r in sorted(duplicate_rows, key=lambda r: r['additional_tracked_occurrence_bytes'], reverse=True):
            output.write(json.dumps(r, separators=(',', ':')) + '\n')
    final = run(['worktree', 'list', '--porcelain'])
    (OUT / 'registrations-history-after.txt').write_bytes(final)
    summary = {'schema': 'balloonspace-worktree-history-comparison/v1', 'completed_utc': utc(), 'root_head_at_capture': head_snapshot,
               'baselines': BASELINES, 'registrations': len(records), 'registration_snapshot_equal_before_after': raw == final,
               'git_mutations': False, 'worktrees': records, 'cross_worktree_duplicate_blob_ids': len(duplicate_rows),
               'cross_worktree_head_blob_duplicate_occurrence_bytes': sum(r['additional_tracked_occurrence_bytes'] for r in duplicate_rows),
               'duplicate_bytes_are_git_HEAD_logical_occurrences_not_physical_reclaim': True}
    (OUT / 'history-summary.json').write_text(json.dumps(summary, indent=2) + '\n')
    print(json.dumps({'history_complete': True, 'worktrees': len(records), 'head_duplicate_occurrence_bytes': summary['cross_worktree_head_blob_duplicate_occurrence_bytes']}), flush=True)

if __name__ == '__main__': main()
