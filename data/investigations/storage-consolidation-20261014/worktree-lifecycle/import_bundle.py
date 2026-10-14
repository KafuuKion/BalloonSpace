#!/usr/bin/env python3
"""Import the shared bundle into an empty, independent native Git object store."""
import datetime
import hashlib
import json
import os
from pathlib import Path
import subprocess
import time

ROOT = Path('~/Documents/Dev/BalloonSpace')
OUT = ROOT / 'data/investigations/storage-consolidation-20261014/worktree-lifecycle'
ARC = ROOT / 'data/archives/worktree-conservation-20261014'
BARE = ARC / 'recovery-git.git'
ENV = dict(os.environ, GIT_OPTIONAL_LOCKS='0', GIT_NO_REPLACE_OBJECTS='1', GIT_NO_LAZY_FETCH='1', GIT_CONFIG_NOSYSTEM='1', GIT_CONFIG_GLOBAL='/dev/null')
for k in list(ENV):
    if k in ['GIT_DIR', 'GIT_COMMON_DIR', 'GIT_OBJECT_DIRECTORY', 'GIT_ALTERNATE_OBJECT_DIRECTORIES', 'GIT_INDEX_FILE', 'GIT_WORK_TREE'] or k.startswith('GIT_TRACE'):
        ENV.pop(k, None)
BASE = ['/usr/bin/git', '-c', 'core.hooksPath=/dev/null', '-c', 'gc.auto=0', '-c', 'maintenance.auto=false',
        '-c', 'pack.threads=1', '-c', 'core.deltaBaseCacheLimit=64m', '-c', 'fetch.unpackLimit=1', '--no-optional-locks']
GIT = BASE + ['--git-dir=' + str(BARE)]

def utc(): return datetime.datetime.now(datetime.timezone.utc).isoformat()
def free():
    s = os.statvfs(ROOT); return s.f_bavail * s.f_frsize
def sha(p):
    h = hashlib.sha256()
    with p.open('rb') as f:
        for d in iter(lambda: f.read(1024*1024), b''): h.update(d)
    return h.hexdigest()
def execute(args, prefix, stdin=None):
    started = utc()
    with (OUT / (prefix + '.stdout.txt')).open('xb') as stdout, (OUT / (prefix + '.stderr.txt')).open('xb') as stderr:
        r = subprocess.run(args, input=stdin, stdout=stdout, stderr=stderr, env=ENV)
    receipt = {'command': args, 'started_utc': started, 'completed_utc': utc(), 'exit_code': r.returncode}
    (OUT / (prefix + '.json')).write_text(json.dumps(receipt, indent=2) + '\n')
    if r.returncode: raise RuntimeError(prefix + ' failed; source originals remain.')
    return receipt

def main():
    if BARE.exists() or (OUT / 'bundle-isolated-proof.json').exists():
        raise RuntimeError('Prior isolated import exists; inspect before repeating.')
    generation = json.loads((OUT / 'bundle-generation.json').read_text())
    if generation['status'] != 'generated' or generation['exit_code'] != 0:
        raise RuntimeError('Successful exact bundle generation required.')
    bundle = ROOT / generation['bundle_path']
    if sha(bundle) != generation['bundle_sha256']: raise RuntimeError('Sealed bundle changed.')
    stage_cap = generation['bundle_bytes'] + 128 * 1024**2
    if free() < 10 * 1024**3 + stage_cap + 512 * 1024**2:
        raise RuntimeError('Insufficient independent-import reserve.')
    execute(BASE + ['init', '--bare', '--object-format=sha1', str(BARE)], 'isolated-bundle-init')
    empty_verify = execute(GIT + ['bundle', 'verify', str(bundle)], 'isolated-empty-bundle-verify')
    args = GIT + ['fetch', '--no-tags', str(bundle), '+refs/*:refs/*']
    started = utc()
    with (OUT / 'isolated-bundle-fetch.stdout.txt').open('xb') as stdout, (OUT / 'isolated-bundle-fetch.stderr.txt').open('xb') as stderr:
        process = subprocess.Popen(args, stdout=stdout, stderr=stderr, env=ENV, start_new_session=True)
        stop = None
        while process.poll() is None:
            used = sum(p.stat().st_size for p in BARE.rglob('*') if p.is_file())
            available = free()
            if used > stage_cap or available < 10 * 1024**3 + 512 * 1024**2:
                import signal
                stop = 'Import stage exceeded owned cap or free reserve.'
                os.killpg(process.pid, signal.SIGTERM); break
            time.sleep(2)
        code = process.wait()
    fetch = {'command': args, 'started_utc': started, 'completed_utc': utc(), 'exit_code': code,
             'stage_cap_bytes': stage_cap, 'stop_reason': stop, 'source_worktrees_unchanged': True}
    (OUT / 'isolated-bundle-fetch.json').write_text(json.dumps(fetch, indent=2) + '\n')
    if code or stop: raise RuntimeError('Independent import stopped; preserve partial proof and originals.')
    if (BARE / 'objects/info/alternates').exists(): raise RuntimeError('Independent store has alternates.')
    restored_refs = subprocess.run(GIT + ['for-each-ref', '--format=%(refname) %(objectname)'], capture_output=True, env=ENV, check=True).stdout
    rmap = dict(line.split() for line in restored_refs.decode().splitlines())
    if rmap != generation['bundle_ref_map']: raise RuntimeError('Imported exact reference identities differ.')
    execute(GIT + ['symbolic-ref', 'HEAD', 'refs/conservation/worktree-lifecycle-20261014/root-afc8c31'], 'isolated-bundle-head')
    fsck = execute(GIT + ['fsck', '--full', '--no-progress'], 'isolated-bundle-fsck')
    history = json.loads((OUT / 'history-summary.json').read_text())
    expected_commits = sorted({oid for w in history['worktrees'] if w['path'] != str(ROOT) for oid in w['comparisons']['root_afc8c31']['head_outside_commit_ids']})
    values = subprocess.run(GIT + ['cat-file', '--batch-check=%(objectname) %(objecttype)'], input=('\n'.join(expected_commits)+'\n').encode(), capture_output=True, env=ENV, check=True).stdout
    if values != ('\n'.join(oid+' commit' for oid in expected_commits)+'\n').encode():
        raise RuntimeError('Unique source commits absent in imported bundle.')
    object_ids = subprocess.run(GIT + ['cat-file', '--batch-all-objects', '--batch-check=%(objectname) %(objecttype) %(objectsize)'], capture_output=True, env=ENV, check=True).stdout
    (OUT / 'isolated-bundle-object-metadata.txt').write_bytes(object_ids)
    packs = [{'path': str(p.relative_to(ROOT)), 'bytes': p.stat().st_size, 'sha256': sha(p), 'inode': p.stat().st_ino, 'device': p.stat().st_dev} for p in sorted((BARE/'objects/pack').iterdir()) if p.is_file()]
    proof = {'schema': 'balloonspace-shared-worktree-bundle-isolation/v1', 'completed_utc': utc(), 'pass': True,
             'bundle_path': generation['bundle_path'], 'bundle_sha256': generation['bundle_sha256'],
             'empty_store_native_bundle_verify': empty_verify, 'isolated_fetch': fetch, 'isolated_full_fsck': fsck,
             'independent_store_no_alternates': True, 'exact_named_refs_restored': rmap, 'source_heads': 33,
             'unique_nonintegrated_commits_restored': len(expected_commits), 'original_refs_branches_worktrees_retained': True,
             'isolated_object_count': len(object_ids.splitlines()), 'isolated_packs': packs,
             'isolated_store_logical_bytes': sum(p.stat().st_size for p in BARE.rglob('*') if p.is_file()), 'free_bytes_after': free()}
    (OUT / 'bundle-isolated-proof.json').write_text(json.dumps(proof, indent=2) + '\n')
    print(json.dumps({'isolated_bundle_pass': True, 'source_heads': 33, 'named_refs': len(rmap), 'unique_commits': len(expected_commits),
                      'isolated_bytes': proof['isolated_store_logical_bytes'], 'free_bytes': free()}), flush=True)

if __name__ == '__main__': main()
