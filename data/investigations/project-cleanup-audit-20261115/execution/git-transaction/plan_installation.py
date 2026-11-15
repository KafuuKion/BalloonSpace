#!/usr/bin/env python3
"""Read-only exact move plan for the main mutation owner; never performs a move."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

sys.path.insert(0, str(Path(__file__).resolve().parent))
from prepare_transaction import git, inventory, stamp

p = argparse.ArgumentParser(description=__doc__)
p.add_argument('--candidate', required=True, type=Path)
p.add_argument('--allow-pending-worktrees', action='store_true', help='Read-only draft plan with explicit installation blocker; never makes it installable')
p.add_argument('--retired', required=True, type=Path, help='New project-root __deprecated child')
a = p.parse_args()
candidate = a.candidate.resolve()
ready = json.loads((candidate / 'READY.json').read_text())
source = Path(json.loads((candidate / 'INPUT.json').read_text())['source'])
common = Path(git(source, 'rev-parse', '--path-format=absolute', '--git-common-dir').decode().strip())
retired = a.retired.resolve()
if not retired.is_relative_to(source / '__deprecated') or retired == source / '__deprecated':
    raise RuntimeError('Retirement target must be a dedicated child of this project __deprecated')
if retired.exists(): raise RuntimeError('Retirement destination already exists; no clobber allowed')
if ready['status'] != 'ISOLATED_CANDIDATE_READY_NOT_INSTALLED': raise RuntimeError('Candidate is not ready')
if stamp(source, common) != ready['source_stamp']: raise RuntimeError('Source refs/HEAD/index changed since candidate build')
if git(source, 'diff', '--cached', '--name-only', '--no-ext-diff'): raise RuntimeError('Stage is no longer empty')
worktrees = git(source, 'worktree', 'list', '--porcelain').decode()
worktree_count = sum(line.startswith('worktree ') for line in worktrees.splitlines())
if worktree_count != 1 and not a.allow_pending_worktrees:
    raise RuntimeError('Finish supported worktree retirement before main installation')
for name in ('shallow', 'MERGE_HEAD', 'REBASE_HEAD', 'CHERRY_PICK_HEAD', 'REVERT_HEAD', 'AUTO_MERGE', 'BISECT_LOG'):
    if (common / name).exists(): raise RuntimeError('Resolve active/special Git state first: '+name)
locks = [common / name for name in ('index.lock', 'packed-refs.lock', 'HEAD.lock', 'config.lock', 'shallow.lock')]
if (common / 'refs').exists(): locks.extend((common / 'refs').rglob('*.lock'))
if any(path.exists() for path in locks): raise RuntimeError('Git transaction lock file present; owner must inspect activity')
old_objects = json.loads((candidate / 'source-physical-objects.json').read_text())
if inventory(source) != {oid: tuple(value) for oid, value in old_objects.items()}:
    raise RuntimeError('Source physical object inventory changed since candidate build')
new_index = candidate / 'candidate-index'
if hashlib.sha256(new_index.read_bytes()).hexdigest() != ready['candidate_index_sha256']:
    raise RuntimeError('Candidate index changed')
result = candidate / 'result.git'
if (result / 'objects/info/alternates').exists(): raise RuntimeError('Candidate objects depend on source')
if inventory(result).keys() != set(json.loads((candidate / 'pack-keep-oids.json').read_text())):
    raise RuntimeError('Candidate physical object inventory changed')
if os.stat(common).st_dev != os.stat(candidate).st_dev:
    raise RuntimeError('Use a separately reviewed copy-and-verify transaction for different filesystems')
retire = []
for name in ('objects', 'refs', 'packed-refs', 'logs', 'index', 'ORIG_HEAD', 'FETCH_HEAD'):
    path = common / name
    if path.exists(): retire.append(dict(source=str(path), destination=str(retired / 'original-git' / name)))
install = [dict(source=str(result / 'objects'), destination=str(common / 'objects')),
           dict(source=str(result / 'refs'), destination=str(common / 'refs')),
           dict(source=str(new_index), destination=str(common / 'index'))]
print(json.dumps(dict(mode='READ_ONLY_PLAN_NO_MOVES', installable=worktree_count == 1, worktree_count=worktree_count,
                      installation_blockers=[] if worktree_count == 1 else ['Finish supported worktree retirement and rerun this plan without --allow-pending-worktrees'], source=str(source),
                      candidate=str(candidate), retirement=str(retired),
                      execution_owner='main agent; sandbox escalation for main .git required',
                      barrier='no Git writers, open GitAI actions, build or worktree controllers during the journaled swap',
                      retire_moves=retire, install_moves=install,
                      preserved_in_place=['.git/HEAD symbolic branch', '.git/config', '.git/hooks', 'all working-tree file bytes'],
                      ordering='create new retirement directory; journal each no-clobber rename; retire old admin components, install three new components; verify before releasing barrier',
                      rollback='reverse completed install renames to candidate paths, then reverse completed retirement renames; original index and refs remain exact bytes',
                      final_checks=['HEAD equals mapped original HEAD', 'stage empty', 'original dirty working-tree bytes preserved',
                                    '348 release input hashes equal confirmed manifest', '711 approved OIDs absent from new objects',
                                    'all nonapproved blobs and all mapped commit/tree identities remain under conservation ref',
                                    'git fsck --connectivity-only --no-reflogs only', 'storage_check at final milestone'],
                      cleanup='move retired original Git material and stopped rewrite.git to dedicated __deprecated child; user empties it; never purge',
                      physical_reclamation_from_same_volume_moves=0), indent=2))
