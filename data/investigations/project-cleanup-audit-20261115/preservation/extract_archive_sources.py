#!/usr/bin/env python3
"""Select author code, small conditions and reports from approved E carriers.

The carrier stays in place. No whole-checkout restore and no Git mutation.
Member content is indexed by SHA256; cache/raw members are not duplicated.
"""
import concurrent.futures
import hashlib
import json
import os
from pathlib import Path, PurePosixPath
import tarfile
import threading
import time
import zipfile

BASE = Path(__file__).resolve().parents[1]
OUT = BASE / 'preservation/archive-sources'
POOL = OUT / 'pool'
CODE = {'.swift', '.py', '.sh', '.bash', '.zsh', '.c', '.h', '.cpp', '.hpp', '.m', '.mm', '.metal', '.js', '.ts', '.tsx', '.jsx', '.rs', '.glsl', '.patch', '.diff', '.toml', '.yaml', '.yml', '.plist', '.ini', '.cfg', '.settings'}
SKIP = {'.git', '.build', 'build-cache', 'ModuleCache', 'ModuleCache.noindex', 'index', 'index-store', 'checkouts', 'repositories', 'node_modules', '__pycache__', 'DerivedData', 'dSYMs'}
lock = threading.Lock()
counts = {'carriers': 0, 'members': 0, 'retained': 0, 'retained_bytes': 0, 'errors': 0}


def choose(name, size):
    p = PurePosixPath(name)
    if name.startswith('/') or '..' in p.parts or set(p.parts) & SKIP:
        return None
    low = name.lower()
    if any(x in low for x in ('build.db', 'discoveredtests', 'derivedsources', 'output-file-map', 'swift-version--', '.swiftmodule/')):
        return None
    ext = p.suffix.lower()
    if ext in CODE or p.name in {'Package.resolved', 'Makefile', 'Dockerfile', '.gitignore'}:
        return 'author-source'
    if ext in {'.md', '.rst'}:
        return 'report'
    if ext in {'.json', '.xml', '.csv', '.txt', '.bytes'}:
        if size <= 256*1024:
            return 'small-condition-or-report'
        if size <= 8*1024*1024 and any(x in low for x in ('input', 'initial', 'fixture', 'profile', 'settings', 'config', 'parameters', 'summary', 'result', 'decision', 'manifest', 'source-pin')) and not any(x in low for x in ('stdout', 'trajectory', 'frames', 'raw/', 'trace')):
            return 'condition-or-result'
    if ext in {'.npz', '.balloonmesh', '.npy'} and size <= 8*1024*1024 and any(x in low for x in ('input', 'initial', 'fixture', 'mesh', 'reference', 'seed')):
        return 'compact-input'
    return None


def save(carrier, name, body, kind, stream):
    sha = hashlib.sha256(body).hexdigest()
    dest = POOL / sha[:2] / sha
    dest.parent.mkdir(parents=True, exist_ok=True)
    try:
        with dest.open('xb') as f:
            f.write(body)
    except FileExistsError:
        pass
    row = {'carrier': carrier, 'member': name, 'size': len(body), 'sha256': sha, 'kind': kind, 'pool': str(dest.relative_to(BASE))}
    with lock:
        stream.write(json.dumps(row, ensure_ascii=False)+'\n')
        counts['retained'] += 1
        counts['retained_bytes'] += len(body)


def process(row, members, carriers):
    path = Path(row['absolute'])
    result = {'path': str(path), 'size': row['logical_bytes'], 'member_count': 0, 'selected': 0, 'status': 'ok'}
    try:
        st = path.stat()
        if st.st_size != row['logical_bytes'] or st.st_mtime_ns != row['mtime_ns']:
            raise RuntimeError('carrier changed since audit; kept in place')
        if zipfile.is_zipfile(path):
            with zipfile.ZipFile(path) as z:
                for item in z.infolist():
                    if item.is_dir(): continue
                    result['member_count'] += 1
                    kind = choose(item.filename, item.file_size)
                    if kind:
                        save(str(path), item.filename, z.read(item), kind, members)
                        result['selected'] += 1
        else:
            with tarfile.open(path, 'r|*') as t:
                for item in t:
                    if not item.isfile(): continue
                    result['member_count'] += 1
                    kind = choose(item.name, item.size)
                    if kind:
                        save(str(path), item.name, t.extractfile(item).read(), kind, members)
                        result['selected'] += 1
    except Exception as e:
        result['status'] = 'kept-original-error'
        result['error'] = str(e)
    with lock:
        counts['carriers'] += 1
        counts['members'] += result['member_count']
        counts['errors'] += result['status'] != 'ok'
        carriers.write(json.dumps(result, ensure_ascii=False)+'\n')
        members.flush(); carriers.flush()
        (OUT/'progress.json').write_text(json.dumps(counts, indent=2)+'\n')
    return result


def main():
    OUT.mkdir(parents=True, exist_ok=True)
    plans = []
    for line in (BASE/'project-scan.ndjson').open():
        r = json.loads(line)
        rel = r.get('path', '')
        if r.get('kind') != 'file' or not rel.startswith(('data/investigations/', 'data/exports/', 'data/archives/', 'data/test-data/', 'data/tmp/', 'data/build-evidence/', 'data/tests/', 'data/source-candidates/')) or rel.startswith('data/investigations/project-cleanup-audit-20261115/'):
            continue
        low = rel.lower()
        if not low.endswith(('.tar.xz', '.tar.gz', '.tgz', '.tar', '.zip')):
            continue
        # Compiler and object-store archives carry no required experiment source.
        if any(x in low for x in ('cli-cache', 'module-cache', 'build-cache', 'nested-build-evidence', 'git-ai-', 'gitai-', 'git-native', 'git-original')):
            continue
        r['absolute'] = str(Path(r['root']) / rel)
        plans.append(r)
    (OUT/'plan.json').write_text(json.dumps({'carriers': plans}, ensure_ascii=False, indent=2)+'\n')
    print(json.dumps({'planned_carriers': len(plans), 'carrier_bytes': sum(r['logical_bytes'] for r in plans)}), flush=True)
    with (OUT/'members.jsonl').open('w') as members, (OUT/'carriers.jsonl').open('w') as carriers:
        with concurrent.futures.ThreadPoolExecutor(max_workers=3) as ex:
            list(ex.map(lambda r: process(r, members, carriers), plans))
    # Read back every newly retained object independently of the archive reader.
    verified = 0
    for p in POOL.glob('*/*'):
        if hashlib.sha256(p.read_bytes()).hexdigest() != p.name:
            raise RuntimeError('pool readback mismatch: '+str(p))
        verified += 1
    counts.update(unique_objects_verified=verified, completed_utc=time.strftime('%Y-%m-%dT%H:%M:%SZ', time.gmtime()))
    (OUT/'verification.json').write_text(json.dumps(counts, indent=2)+'\n')
    print(json.dumps(counts), flush=True)


if __name__ == '__main__':
    main()
