#!/usr/bin/env python3
"""Delete only the exact frozen, independently reviewed disposable snapshot.

Run without --execute to prepare a reviewable plan. Execution requires its
SHA-256, the direct user authorization and unchanged complete path identities.
Never follows links or acts outside project-root __deprecated.
"""
import argparse
import datetime
import gzip
import hashlib
import json
import os
from pathlib import Path
import stat
import subprocess

BASE = Path('~/Documents/Dev/BalloonSpace')
REPORT = BASE / 'data/investigations/storage-consolidation-20261014'
TARGET = BASE / '__deprecated'
PLAN = REPORT / 'root/release-deprecated-plan-20261014.json'
AUTH = REPORT / 'root/user-release-space-approval-20261014.json'


def sha(path):
    h = hashlib.sha256()
    with path.open('rb') as f:
        for block in iter(lambda: f.read(1024 * 1024), b''):
            h.update(block)
    return h.hexdigest()


def row(path):
    s = path.lstat()
    kind = 'regular' if stat.S_ISREG(s.st_mode) else 'directory' if stat.S_ISDIR(s.st_mode) else 'symlink' if stat.S_ISLNK(s.st_mode) else 'unsupported'
    assert kind != 'unsupported', 'Unsupported member: ' + str(path)
    return dict(path=str(path.relative_to(TARGET)), device=s.st_dev, inode=s.st_ino,
                uid=s.st_uid, gid=s.st_gid, mode=stat.S_IMODE(s.st_mode), mtime_ns=s.st_mtime_ns,
                type=kind, logical_bytes=s.st_size if kind == 'regular' else 0,
                allocated_bytes=s.st_blocks * 512 if kind == 'regular' else 0,
                link_target=os.readlink(path) if kind == 'symlink' else '')


def census():
    assert TARGET.is_dir() and not TARGET.is_symlink()
    rows = []
    stack = [TARGET]
    while stack:
        parent = stack.pop()
        for p in sorted(parent.iterdir()):
            assert p.name not in {'.git', '.git-ai'}, 'Git sentinel in disposable boundary'
            r = row(p)
            rows.append(r)
            if r['type'] == 'directory':
                stack.append(p)
    return sorted(rows, key=lambda r: r['path'])


def quiet():
    g = subprocess.run(['/usr/bin/git', '-C', str(BASE), 'worktree', 'list', '--porcelain'], capture_output=True, text=True, check=True)
    assert not any(x.startswith('worktree ' + str(TARGET) + '/') for x in g.stdout.splitlines()), 'Registered worktree under boundary'
    p = subprocess.run(['/usr/sbin/lsof', '-t', '+D', str(TARGET)], capture_output=True, text=True)
    assert p.returncode in (0, 1) and not p.stdout.strip(), 'Live handles or lsof failure'


def validate_review(actual):
    proof_path = REPORT / 'report/deprecated-safety/safety-table.json'
    proof = json.loads(proof_path.read_text())
    assert proof['conclusion']['all_current_contents_user_deletable_anytime'] is True
    raw = BASE / proof['snapshot']['metadata_artifact']
    assert sha(raw) == proof['snapshot']['metadata_artifact_sha256']
    old = json.loads(gzip.decompress(raw.read_bytes()))['rows']
    expected = {r['path']: dict(r, logical_bytes=r['logical_bytes'] if r['type'] == 'regular' else 0) for r in old}
    # Three later DS_Store-only disposals are separately reviewed in full.
    for name in ('source', 'accidental-archive', 'restore-test'):
        receipt = json.loads((REPORT / ('root/retire-reviewed-storage-review-' + name + '.json')).read_text())
        assert receipt['state'] == 'verified' and receipt['same_volume'] is True
        prefix = str(Path(receipt['new']).relative_to('__deprecated'))
        for r in receipt['after']:
            key = prefix if r['path'] == '.' else prefix + '/' + r['path']
            expected[key] = dict(path=key, device=r['dev'], inode=r['inode'], uid=r['uid'], gid=r['gid'],
                                 mode=r['mode'], mtime_ns=r['mtime_ns'], type={'file':'regular','dir':'directory','link':'symlink'}[r['type']],
                                 logical_bytes=r.get('bytes', 0), link_target=r.get('target', ''))
    parents = {'archive-reviewed-20261014', 'archive-reviewed-20261014/dsstore-storage-review-20261005'}
    actual_map = {r['path']: r for r in actual}
    assert set(actual_map) == set(expected) | parents, 'Unreviewed new or missing member'
    keys = ('device','inode','uid','gid','mode','mtime_ns','type','logical_bytes','link_target')
    for key, e in expected.items():
        a = actual_map[key]
        assert all(a[k] == e[k] for k in keys), 'Changed reviewed member: ' + key
    return dict(independent_review=str(proof_path.relative_to(BASE)), reviewed_snapshot_sha256=sha(raw),
                added_dsstore_review='data/investigations/storage-consolidation-20261014/report/archive-preservation-review/dsstore-storage-review-20261005.json')


def free_bytes():
    s = os.statvfs(BASE)
    return s.f_bavail * s.f_frsize


parser = argparse.ArgumentParser()
parser.add_argument('--execute', action='store_true')
parser.add_argument('--plan-sha256')
args = parser.parse_args()
auth = json.loads(AUTH.read_text())
assert '__deprecated' in auth['allowed_deletion_boundaries']
quiet()
actual = census()
if not args.execute:
    review = validate_review(actual)
    plan = dict(schema=1, target='__deprecated', authorization=str(AUTH.relative_to(BASE)),
                authorization_sha256=sha(AUTH), review=review,
                logical_bytes=sum(r['logical_bytes'] for r in actual),
                allocated_bytes_by_unique_inode=sum(r['allocated_bytes'] for r in actual),
                before_free_bytes=free_bytes(), rows=actual, keep_container=True,
                created_utc=datetime.datetime.now(datetime.timezone.utc).isoformat())
    PLAN.write_text(json.dumps(plan, indent=2) + '\n')
    print(json.dumps({k: v for k, v in plan.items() if k != 'rows'}))
    print('plan_sha256=' + sha(PLAN))
else:
    assert args.plan_sha256 and sha(PLAN) == args.plan_sha256, 'Exact approved plan required'
    plan = json.loads(PLAN.read_text())
    assert sha(AUTH) == plan['authorization_sha256']
    assert actual == plan['rows'], 'Complete disposable snapshot changed'
    log_path = REPORT / 'root/release-deprecated-actions-20261014.jsonl'
    before = free_bytes()
    with log_path.open('x') as log:
        # Complete preflight precedes the first deletion. Recheck each leaf again.
        for r in sorted(actual, key=lambda x: (x['path'].count('/'), x['path']), reverse=True):
            p = TARGET / r['path']
            assert not p.parent.is_symlink()
            current = row(p)
            # Directory timestamps change as children are removed; identity does not.
            keys = ('device','inode','uid','gid','mode','type') if r['type'] == 'directory' else tuple(r)
            assert all(current[k] == r[k] for k in keys), 'Member changed during deletion: ' + r['path']
            os.rmdir(p) if r['type'] == 'directory' else os.unlink(p)
            log.write(json.dumps(dict(path=r['path'], type=r['type'], device=r['device'], inode=r['inode'])) + '\n')
        log.flush()
        os.fsync(log.fileno())
    assert not list(TARGET.iterdir())
    receipt = dict(schema=1, state='deleted-authorized-verified-disposable-snapshot', target='__deprecated',
                   plan_sha256=args.plan_sha256, authorization_sha256=sha(AUTH),
                   logical_bytes_removed=plan['logical_bytes'], allocated_bytes_removed_by_inode=plan['allocated_bytes_by_unique_inode'],
                   before_free_bytes=before, after_free_bytes=free_bytes(),
                   global_free_space_delta=free_bytes()-before,
                   attribution='Global delta includes concurrent unrelated activity and APFS shared blocks; path footprint is separately recorded.',
                   deleted_entries=len(actual), container_retained=True,
                   completed_utc=datetime.datetime.now(datetime.timezone.utc).isoformat())
    (REPORT / 'root/release-deprecated-completed-20261014.json').write_text(json.dumps(receipt, indent=2)+'\n')
    print(json.dumps(receipt))
