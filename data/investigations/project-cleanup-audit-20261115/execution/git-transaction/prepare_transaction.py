#!/usr/bin/env python3
"""Build a new isolated G candidate. Never install it into the source repository.

The only content deletion filter is a pinned git-filter-repo OID list. Native
mktree provides an independent expected tree map. Every other physical blob and
all commit histories survive beneath a dedicated conservation ref.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import time

HERE = Path(__file__).resolve().parent
TOOL = HERE / 'tools/git-filter-repo-v2.47.0'
TOOL_SHA = '67447413e273fc76809289111748870b6f6072f08b17efe94863a92d810b7d94'
FLOOR = 10 * 1024**3
ENV = dict(os.environ, GIT_NO_REPLACE_OBJECTS='1', GIT_OPTIONAL_LOCKS='0',
           GIT_TERMINAL_PROMPT='0', GIT_AUTHOR_NAME='BalloonSpace conservation',
           GIT_AUTHOR_EMAIL='local-conservation@invalid',
           GIT_COMMITTER_NAME='BalloonSpace conservation',
           GIT_COMMITTER_EMAIL='local-conservation@invalid',
           GIT_AUTHOR_DATE='2000-01-01T00:00:00Z', GIT_COMMITTER_DATE='2000-01-01T00:00:00Z')
# Disallow inherited object paths or config injection. Source reads still use its
# local config; every mutation targets a newly initialized, hook-free bare repo.
for key in list(ENV):
    if key in ('GIT_DIR', 'GIT_WORK_TREE', 'GIT_COMMON_DIR', 'GIT_INDEX_FILE',
               'GIT_OBJECT_DIRECTORY', 'GIT_ALTERNATE_OBJECT_DIRECTORIES',
               'GIT_REPLACE_REF_BASE', 'GIT_CONFIG_PARAMETERS', 'GIT_CONFIG_COUNT') or key.startswith(('GIT_CONFIG_KEY_', 'GIT_CONFIG_VALUE_')):
        ENV.pop(key, None)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def save(path, value):
    path.write_text(json.dumps(value, indent=2, ensure_ascii=False) + '\n')


def git(repo, *args, data=None, replacements=False):
    env = ENV.copy()
    if replacements:
        env.pop('GIT_NO_REPLACE_OBJECTS', None)
    command = ['git', '-c', 'core.hooksPath=/dev/null', '-c', 'gc.auto=0', '-C', str(repo), *map(str, args)]
    return subprocess.check_output(command, input=data, env=env)


def disk(path):
    free = shutil.disk_usage(path).free
    if free < FLOOR:
        raise RuntimeError(f'Free-space floor violated: {free} < {FLOOR}')
    return free


def inventory(repo):
    raw = git(repo, 'cat-file', '--batch-all-objects', '--unordered',
              '--batch-check=%(objectname) %(objecttype) %(objectsize)')
    result = {}
    for line in raw.splitlines():
        oid, kind, size = line.decode().split()
        if kind not in ('blob', 'tree', 'commit'):
            raise RuntimeError(f'Unsupported object type {kind}: {oid}; retain source and extend reviewed plan first')
        result[oid] = (kind, int(size))
    return result


class Batch:
    def __init__(self, repo):
        self.proc = subprocess.Popen(['git', '-c', 'core.hooksPath=/dev/null', '-C', str(repo),
                                      'cat-file', '--batch'], stdin=subprocess.PIPE,
                                     stdout=subprocess.PIPE, env=ENV)
    def read(self, oid):
        self.proc.stdin.write(oid.encode() + b'\n')
        self.proc.stdin.flush()
        header = self.proc.stdout.readline().split()
        if len(header) != 3:
            raise RuntimeError(f'Missing object {oid}: {header!r}')
        data = self.proc.stdout.read(int(header[2]))
        assert self.proc.stdout.read(1) == b'\n'
        return data
    def close(self):
        self.proc.stdin.close()
        if self.proc.wait():
            raise RuntimeError('cat-file failed')


def tree_entries(raw):
    entries, pos = [], 0
    while pos < len(raw):
        end = raw.index(b'\0', pos)
        mode, name = raw[pos:end].split(b' ', 1)
        oid = raw[end+1:end+21].hex()
        entries.append((mode, name, oid))
        pos = end + 21
    return entries


def commit_parts(raw):
    header, message = raw.split(b'\n\n', 1)
    fields = header.split(b'\n')
    tree = fields[0].split()[1].decode()
    parents = [x.split()[1].decode() for x in fields if x.startswith(b'parent ')]
    metadata = [x for x in fields if not x.startswith((b'tree ', b'parent '))]
    if any(not x.startswith((b'author ', b'committer ', b'encoding ')) for x in metadata):
        raise RuntimeError('Signed/mergetag/other extended commit header requires an explicit preservation plan')
    return tree, parents, metadata, message


def protected_release(repo, oid, manifest):
    rows = {}
    for item in git(repo, 'ls-tree', '-r', '-z', '--full-tree', oid).split(b'\0'):
        if not item: continue
        metadata, path = item.split(b'\t', 1)
        mode, kind, blob = metadata.split()
        rows[path.decode('utf-8', 'surrogateescape')] = (kind, blob.decode())
    batch = Batch(repo)
    checked = []
    for item in manifest['files']:
        kind, blob = rows[item['path']]
        if kind != b'blob': raise RuntimeError(f"Protected input is not a blob: {item['path']}")
        data = batch.read(blob)
        digest = sha(data)
        if digest != item['sha256'] or len(data) != item['bytes']:
            raise RuntimeError(f"Protected release input mismatch: {oid}:{item['path']}")
        checked.append(dict(path=item['path'], blob=blob, sha256=digest, bytes=len(data)))
    batch.close()
    fingerprint = sha(''.join(x['path']+'\t'+x['sha256']+'\n' for x in checked).encode())
    if fingerprint != manifest['release_inputs_sha256']:
        raise RuntimeError('Protected manifest fingerprint mismatch')
    return dict(commit=oid, release_inputs_sha256=fingerprint, count=len(checked), files=checked)


def refs(repo):
    rows = git(repo, 'for-each-ref', '--format=%(refname) %(objectname)').decode().splitlines()
    return dict(row.split(' ', 1) for row in rows)


def stamp(source, common):
    index = common / 'index'
    return dict(refs=refs(source), head=git(source, 'rev-parse', 'HEAD').decode().strip(),
                symbolic_head=git(source, 'symbolic-ref', '-q', 'HEAD').decode().strip(),
                index_sha256=sha(index.read_bytes()) if index.exists() else None)


def write_refs(repo, mapping):
    if mapping:
        git(repo, 'update-ref', '--stdin', data=''.join(f'update {ref} {oid}\n' for ref, oid in sorted(mapping.items())).encode())


def mktree(repo, entries):
    payload = bytearray()
    for mode, name, oid in entries:
        kind = b'tree' if mode in (b'40000', b'040000') else b'commit' if mode == b'160000' else b'blob'
        payload.extend(mode + b' ' + kind + b' ' + oid.encode() + b'\t' + name + b'\0')
    return git(repo, 'mktree', '-z', '--missing', data=bytes(payload)).decode().strip()


def init_bare(path):
    subprocess.check_call(['git', '-c', 'core.hooksPath=/dev/null', 'init', '--bare', str(path)], env=ENV,
                          stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    git(path, 'config', 'gc.auto', '0')
    git(path, 'config', 'core.hooksPath', '/dev/null')


def run(args):
    start = time.time()
    def progress(message):
        print(f'{time.time()-start:.1f}s {message}', file=sys.stderr, flush=True)
    source = args.source.resolve()
    output = args.output.resolve()
    if output.exists() and not args.resume_filtered:
        raise RuntimeError(f'Output already exists; no overwrite or cleanup allowed: {output}')
    if args.resume_filtered and (not output.exists() or (output/'result.git').exists() or not (output/'rewrite.git/filter-repo/commit-map').exists()):
        raise RuntimeError('Resume requires an existing filtered checkpoint and no result.git')
    common = Path(git(source, 'rev-parse', '--path-format=absolute', '--git-common-dir').decode().strip()).resolve()
    if output == common or output.is_relative_to(common) or common.is_relative_to(output):
        raise RuntimeError('Output and source Git administration paths overlap')
    if sha(TOOL.read_bytes()) != TOOL_SHA:
        raise RuntimeError('Pinned tool SHA256 mismatch')
    approval_bytes = args.approved.read_bytes()
    approval = json.loads(approval_bytes)
    approved = {row['oid'] for row in approval['objects']}
    if len(approved) != args.expected_count or len(approval['objects']) != len(approved):
        raise RuntimeError('Approval count mismatch or duplicate OID')
    if any(len(oid) != 40 or any(c not in '0123456789abcdef' for c in oid) for oid in approved):
        raise RuntimeError('Only full SHA1 OIDs are supported')
    if (common / 'shallow').exists() and (common / 'shallow').stat().st_size:
        raise RuntimeError('Shallow main source needs a separate boundary preservation plan')
    if args.expected_count == 711 and not args.protect_manifest:
        raise RuntimeError('Real G build/preview requires --protect-manifest')
    if git(source, 'diff', '--cached', '--name-only', '--no-ext-diff'):
        raise RuntimeError('Nonempty stage requires a separately reviewed index mapping')
    before = stamp(source, common)
    protect_manifest = json.loads(args.protect_manifest.read_bytes()) if args.protect_manifest else None
    protected = []
    for ref in args.protect_ref or (['HEAD'] if protect_manifest else []):
        oid = git(source, 'rev-parse', '--verify', ref+'^{commit}').decode().strip()
        protected.append(dict(ref=ref, **protected_release(source, oid, protect_manifest)))
    before_free = disk(output.parent)
    objects = inventory(source)
    progress(f'Source inventory: {len(objects)} physical objects')
    for oid in approved:
        if objects.get(oid, ('missing',))[0] != 'blob':
            raise RuntimeError(f'Approved OID is missing or is not a blob: {oid}')
    preview = dict(source=str(source), common=str(common), stamp=before,
                   approved_manifest=str(args.approved.resolve()), approved_manifest_sha256=sha(approval_bytes),
                   approved_count=len(approved), physical_object_count=len(objects),
                   counts={kind: sum(t == kind for t, size in objects.values()) for kind in ('blob', 'tree', 'commit')},
                   logical_bytes=sum(size for kind, size in objects.values()), free_before=before_free,
                   tool_sha256=TOOL_SHA, tool_version='v2.47.0',
                   protected_release_checks=protected, mode='build' if args.build else 'preview')
    if not args.build:
        print(json.dumps(preview, indent=2)); return
    # No source clone/reset/gc/worktree command is used. Only new paths mutate.
    if args.resume_filtered:
        original_input = json.loads((output/'INPUT.json').read_text())
        original_objects = json.loads((output/'source-physical-objects.json').read_text())
        if original_input['stamp'] != before or original_input['approved_manifest_sha256'] != sha(approval_bytes) or {oid:tuple(item) for oid,item in original_objects.items()} != objects:
            raise RuntimeError('Filtered checkpoint source snapshot or approval changed')
        progress('Resuming verified filtered checkpoint; source inventory and stamp unchanged')
    else:
        output.mkdir()
        save(output / 'INPUT.json', preview)
    args.created_output = True
    (output / 'approved-oids.txt').write_text(''.join(x+'\n' for x in sorted(approved)))
    rewrite = output / 'rewrite.git'
    result = output / 'result.git'
    if not args.resume_filtered: init_bare(rewrite)
    (rewrite / 'objects/info/alternates').write_text(str(common / 'objects') + '\n')
    batch = Batch(source)
    trees, commits = {}, {}
    for oid, (kind, size) in objects.items():
        if kind == 'tree': trees[oid] = tree_entries(batch.read(oid))
        elif kind == 'commit': commits[oid] = commit_parts(batch.read(oid))
    batch.close()
    progress(f'Loaded {len(trees)} raw trees and {len(commits)} raw commits')
    save(output / 'source-physical-objects.json', {k: list(v) for k, v in objects.items()})
    tree_map = json.loads((output/'tree-map.json').read_text()) if args.resume_filtered else {}
    empty = mktree(rewrite, [])
    changed_trees = sum(old != new for old,new in tree_map.items())
    def transform_tree(oid):
        nonlocal changed_trees
        if oid in tree_map: return tree_map[oid]
        current = trees[oid]
        entries = []
        for mode, name, child in current:
            if mode in (b'40000', b'040000'):
                new_child = transform_tree(child)
                # Git cannot retain a newly empty directory in a commit snapshot.
                if new_child == empty and child != empty: continue
                entries.append((mode, name, new_child))
            elif child not in approved:
                entries.append((mode, name, child))
        mapped = oid if entries == current else mktree(rewrite, entries)
        changed_trees += mapped != oid
        tree_map[oid] = mapped
        return mapped
    for oid in trees: transform_tree(oid)
    save(output / 'tree-map.json', tree_map)
    progress(f'Native tree map completed: {changed_trees} changed trees')
    # Protect every physical commit, including reflog-only and unreachable code.
    temporary_refs = {f'refs/g-transaction/physical/{oid}': oid for oid in commits}
    for ref, oid in before['refs'].items():
        if not ref.startswith('refs/replace/') and objects[oid][0] == 'commit':
            temporary_refs[ref] = oid
    if not args.resume_filtered:
        write_refs(rewrite, temporary_refs)
        git(rewrite, 'symbolic-ref', 'HEAD', before['symbolic_head'])
    disk(output)
    command = [sys.executable, str(TOOL), '--force', '--no-gc',
               '--strip-blobs-with-ids', str(output / 'approved-oids.txt'),
               '--prune-empty', 'never', '--prune-degenerate', 'never',
               '--preserve-commit-hashes', '--preserve-commit-encoding', '--replace-refs', 'delete-no-add']
    save(output / 'filter-command.json', dict(argv=command, cwd=str(rewrite), GIT_NO_REPLACE_OBJECTS='1'))
    if not args.resume_filtered:
        with (output / 'filter.log').open('wb') as log:
            subprocess.run(command, cwd=rewrite, env=ENV, stdout=log, stderr=subprocess.STDOUT, check=True)
    progress('Official filter-repo completed')
    mapping = {}
    for row in (rewrite / 'filter-repo/commit-map').read_text().splitlines()[1:]:
        old, new = row.split(); mapping[old] = new
    missing = set(commits) - set(mapping)
    if missing or any(mapping[x] == '0'*40 for x in commits):
        raise RuntimeError(f'Physical commits missing/pruned: {sorted(missing)[:5]}')
    commit_map = {oid: mapping[oid] for oid in commits}
    save(output / 'commit-map.json', commit_map)
    batch = Batch(rewrite)
    for old, (tree, parents, metadata, message) in commits.items():
        new_tree, new_parents, new_metadata, new_message = commit_parts(batch.read(commit_map[old]))
        if (new_tree, new_parents, new_metadata, new_message) != (tree_map[tree], [commit_map[p] for p in parents], metadata, message):
            raise RuntimeError(f'Commit conservation mismatch: {old}')
    batch.close()
    progress(f'All {len(commits)} commit metadata and mapped roots verified')
    def mapped(oid):
        if oid in commit_map: return commit_map[oid]
        if oid in tree_map: return tree_map[oid]
        if oid in approved: return None
        if oid in objects: return oid
        raise RuntimeError(f'Replacement key/object absent from physical inventory: {oid}')
    final_refs, ref_plan = {}, []
    for ref, oid in before['refs'].items():
        new_oid = mapped(oid)
        new_ref = ref
        if ref.startswith('refs/replace/'):
            old_key = ref.rsplit('/', 1)[1]
            # Historical filter-repo aliases can name an already absent old
            # object. Keeping the ref name retains only that textual alias.
            new_key = mapped(old_key) if old_key in objects else old_key
            if not new_key or not new_oid: raise RuntimeError(f'Approved blob participates in replacement: {ref}')
            new_ref = 'refs/replace/' + new_key
            if new_key == new_oid:
                ref_plan.append(dict(old_ref=ref, old_oid=oid, new_ref=None, new_oid=None, reason='replacement endpoints converge'))
                continue
        if new_oid:
            if new_ref in final_refs and final_refs[new_ref] != new_oid:
                raise RuntimeError(f'Replacement collision: {new_ref}')
            final_refs[new_ref] = new_oid
        ref_plan.append(dict(old_ref=ref, old_oid=oid, new_ref=new_ref if new_oid else None, new_oid=new_oid))
    save(output / 'ref-map.json', ref_plan)
    # All nonapproved blobs and all mapped trees get a single gc-safe native
    # inventory tree. All physical commits get ancestry beneath one native
    # conservation commit, rather than thousands of live old refs.
    blobs = [oid for oid, (kind, size) in objects.items() if kind == 'blob' and oid not in approved]
    blob_inventory = mktree(rewrite, [(b'100644', oid.encode(), oid) for oid in sorted(blobs)])
    tree_inventory = mktree(rewrite, [(b'040000', old.encode(), new) for old, new in sorted(tree_map.items())])
    inventory_tree = mktree(rewrite, [(b'040000', b'blobs', blob_inventory), (b'040000', b'trees', tree_inventory)])
    parents = {p for tree, ps, meta, msg in commits.values() for p in ps}
    tips = sorted({commit_map[c] for c in commits if c not in parents})
    parent_args = [item for oid in tips for item in ('-p', oid)]
    conservation = git(rewrite, 'commit-tree', inventory_tree, *parent_args,
                       data=b'Conserve all nonapproved physical Git objects for G cleanup 20261115\n').decode().strip()
    conservation_ref = 'refs/conservation/git-cleanup-20261115/nonapproved-physical-objects'
    if conservation_ref in final_refs: raise RuntimeError('Conservation ref already exists')
    final_refs[conservation_ref] = conservation
    keep = set(blobs) | set(tree_map.values()) | set(commit_map.values()) | {blob_inventory, tree_inventory, inventory_tree, conservation}
    save(output / 'pack-keep-oids.json', sorted(keep))
    inverse = {}
    for kind, mp in [('commit', commit_map), ('tree', tree_map)]:
        inverse[kind] = {}
        for old, new in mp.items(): inverse[kind].setdefault(new, []).append(old)
        for olds in inverse[kind].values(): olds.sort()
    save(output / 'inverse-map.json', inverse)
    # Reflogs are evidence, not installed old-root retention mechanisms.
    # Every original physical commit is already conserved; mapped replay plans
    # remain optional. Their raw bytes never enter the new object graph.
    log_sources = [common / 'logs']
    if (common / 'worktrees').exists():
        log_sources.extend(p / 'logs' for p in (common / 'worktrees').iterdir() if p.is_dir())
    log_rows = []
    concurrent_log_retirements = []
    non_reflog_admin_files = []
    for root in log_sources:
        if root.exists():
            for path in sorted(root.rglob('*')):
                if not path.is_file(): continue
                try:
                    raw = path.read_bytes()
                except FileNotFoundError:
                    if path.is_relative_to(common / 'worktrees'):
                        concurrent_log_retirements.append(dict(path=str(path), reason='worktree owner retired admin during read; all physical commits independently conserved'))
                        continue
                    raise
                dest = output / 'source-reflogs' / path.relative_to(common)
                dest.parent.mkdir(parents=True, exist_ok=True); dest.write_bytes(raw)
                if path.name == '.DS_Store':
                    non_reflog_admin_files.append(dict(path=str(path), bytes=len(raw), sha256=sha(raw), classification='macOS admin metadata, preserved raw, no reflog entries'))
                    continue
                entries = []
                for line in raw.splitlines():
                    bits = line.split(b' ', 2)
                    if len(bits) != 3: raise RuntimeError(f'Invalid reflog line: {path}')
                    old, new = [x.decode() for x in bits[:2]]
                    entries.append(dict(old=old, new=new,
                                        mapped_old=('0'*40 if old == '0'*40 else mapped(old) if old in objects else mapped(before['refs']['refs/replace/'+old]) if 'refs/replace/'+old in before['refs'] else None),
                                        mapped_new=('0'*40 if new == '0'*40 else mapped(new) if new in objects else mapped(before['refs']['refs/replace/'+new]) if 'refs/replace/'+new in before['refs'] else None)))
                log_rows.append(dict(path=str(path), sha256=sha(raw), entries=entries))
    save(output / 'reflog-map.json', log_rows)
    save(output / 'concurrent-worktree-reflog-retirements.json', concurrent_log_retirements)
    save(output / 'non-reflog-admin-files.json', non_reflog_admin_files)
    disk(output)
    init_bare(result)
    progress(f'Packing exact retained set of {len(keep)} objects into independent result')
    # Native explicit-object packing: no --all/--reflog/--revs traversal can
    # accidentally import retired source roots or a forbidden delta base.
    pack_cmd = ['git', '-c', 'core.hooksPath=/dev/null', '-C', str(rewrite),
                'pack-objects', '--stdout', '--no-reuse-delta', '--window=10',
                '--depth=50', '--threads=2', '--window-memory=128m']
    with (output / 'pack.log').open('wb') as log, (output / 'pack-input.txt').open('wb') as feed:
        feed.write(''.join(oid+'\n' for oid in sorted(keep)).encode())
    with (output / 'pack.log').open('ab') as log, (output / 'pack-input.txt').open('rb') as feed:
        producer = subprocess.Popen(pack_cmd, stdin=feed, stdout=subprocess.PIPE, stderr=log, env=ENV)
        consumer = subprocess.run(['git', '-c', 'core.hooksPath=/dev/null', '-C', str(result),
                                   'index-pack', '--stdin'], stdin=producer.stdout, stdout=log, stderr=log, env=ENV)
        producer.stdout.close(); pack_rc = producer.wait()
    if pack_rc or consumer.returncode: raise RuntimeError(f'Packing failed: {pack_rc}, {consumer.returncode}')
    progress('Independent pack completed')
    write_refs(result, final_refs)
    git(result, 'symbolic-ref', 'HEAD', before['symbolic_head'])
    actual = inventory(result)
    reachable = {line.split(b' ', 1)[0].decode() for line in git(result, 'rev-list', '--objects', '--all').splitlines()}
    if reachable != keep:
        raise RuntimeError(f'Conservation ref reachability mismatch: {len(keep-reachable)} unrooted objects')
    if set(actual) != keep or approved & set(actual):
        raise RuntimeError(f'Exact packed-object conservation mismatch: extra={len(set(actual)-keep)}, missing={len(keep-set(actual))}')
    if (result / 'objects/info/alternates').exists(): raise RuntimeError('Result unexpectedly depends on source alternates')
    # Direct mapped root IDs prove complete snapshots; replacements are checked
    # enabled separately from raw history so their effect stays observable.
    effective_checks = []
    for ref, old_oid in before['refs'].items():
        if ref.startswith('refs/replace/') or objects[old_oid][0] != 'commit': continue
        old_tree = git(source, 'rev-parse', ref+'^{tree}', replacements=True).decode().strip()
        new_tree = git(result, 'rev-parse', ref+'^{tree}', replacements=True).decode().strip()
        if new_tree != tree_map[old_tree]: raise RuntimeError(f'Effective reference tree changed unexpectedly: {ref}')
        effective_checks.append(dict(ref=ref, old_tree=old_tree, new_tree=new_tree))
    save(output / 'effective-ref-tree-checks.json', effective_checks)
    protected_after = [dict(ref=row['ref'], **protected_release(result, commit_map[row['commit']], protect_manifest)) for row in protected]
    save(output / 'protected-release-checks.json', dict(before=protected, after=protected_after))
    # Prepare the future empty-stage index without opening the source index
    # for mutation or writing any checkout file.
    candidate_index = output / 'candidate-index'
    subprocess.run(['git', '-c', 'core.hooksPath=/dev/null', '-C', str(result),
                    'read-tree', commit_map[before['head']]],
                   env=dict(ENV, GIT_INDEX_FILE=str(candidate_index)), check=True)
    if inventory(source) != objects:
        raise RuntimeError('Source physical object inventory changed; candidate is stale; do not install')
    after = stamp(source, common)
    progress('Source inventory, refs, HEAD and index unchanged; protected release checks passed')
    if before != after: raise RuntimeError('Source snapshot changed during build; candidate is stale; do not install')
    # Connectivity only, not a second full-content fsck pass. Hash identity and
    # object-index equality above cover the exact new pack membership.
    with (output / 'connectivity.log').open('wb') as log:
        subprocess.run(['git', '-c', 'core.hooksPath=/dev/null', '-C', str(result),
                        'fsck', '--connectivity-only', '--no-reflogs'], env=ENV, stdout=log, stderr=log, check=True)
    report = dict(status='ISOLATED_CANDIDATE_READY_NOT_INSTALLED', source_unchanged=True,
                  source_stamp=after, approved_absent=len(approved),
                  all_other_blobs_conserved=len(blobs), physical_commits_conserved=len(commits),
                  mapped_trees=len(tree_map), changed_trees=changed_trees,
                  result_physical_objects=len(actual), result_refs=len(final_refs),
                  conservation_ref=conservation_ref, conservation_commit=conservation,
                  independent_objects=True, effective_ref_tree_checks=len(effective_checks),
                  candidate_index=str(candidate_index), candidate_index_sha256=sha(candidate_index.read_bytes()),
                  original_index_semantics='empty stage; original working files untouched',
                  protected_release_fingerprints=[dict(ref=row['ref'], count=row['count'], sha256=row['release_inputs_sha256']) for row in protected_after],
                  source_free_before=before_free, free_after=disk(output),
                  seconds=round(time.time()-start, 3), tool_sha256=TOOL_SHA,
                  main_installation='separate single-owner transaction; this script never mutates source .git')
    save(output / 'READY.json', report)
    print(json.dumps(report, indent=2))


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, required=True)
    parser.add_argument('--approved', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True, help='New directory only; no overwrite')
    parser.add_argument('--expected-count', type=int, default=711)
    parser.add_argument('--resume-filtered', action='store_true', help='Resume same verified source snapshot after filter completion, before result.git exists')
    parser.add_argument('--protect-manifest', type=Path, help='Exact confirmed release input manifest')
    parser.add_argument('--protect-ref', action='append', help='Commit/ref expected to match that release; repeatable, default HEAD')
    parser.add_argument('--build', action='store_true', help='Build only in the new isolated directory')
    args = parser.parse_args()
    args.created_output = False
    try:
        run(args)
    except Exception as error:
        if args.created_output and not (args.output / 'READY.json').exists():
            save(args.output / 'FAILED.json', dict(error=str(error), time=time.time(),
                                                  source_mutations_by_this_script=0))
        raise

if __name__ == '__main__': main()
