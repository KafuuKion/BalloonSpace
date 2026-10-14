#!/usr/bin/env python3
"""Move one assigned topic tree using the project conservation manifest."""
import importlib.util
import json
import os
import subprocess
import sys
import time
from pathlib import Path

REPO = Path('~/Documents/Dev/BalloonSpace')
OUT = REPO / 'data/investigations/storage-consolidation-20261014/report/structure/migration/receipts'
MOVE = REPO / 'data/investigations/storage-consolidation-20261014/root/migrate.py'
spec = importlib.util.spec_from_file_location('project_migrate', MOVE)
project_migrate = importlib.util.module_from_spec(spec)
spec.loader.exec_module(project_migrate)

def move_one(slug: str) -> dict:
    source = REPO / 'data' / slug
    destination = REPO / 'data' / 'investigations' / slug
    if not source.is_dir():
        raise RuntimeError(f'input is not a directory: {source}')
    if destination.exists() or destination.is_symlink():
        raise RuntimeError(f'destination collision: {destination}')

    # lsof only sees open handles under this exact project-owned input tree; it
    # does not enumerate unrelated process arguments or stop any process.
    probe = subprocess.run(
        ['/usr/sbin/lsof', '+D', str(source)],
        stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, timeout=90,
    )
    lines = [line for line in probe.stdout.splitlines() if line.strip()]
    if probe.returncode not in (0, 1):
        raise RuntimeError(f'lsof failed for {source}: {probe.stderr.strip()}')
    if len(lines) > 1:
        raise RuntimeError(f'open handles found for {source}: {lines[1:]}')

    before = project_migrate.manifest(source)
    if source.stat().st_dev != destination.parent.stat().st_dev:
        raise RuntimeError(f'not same-volume: {source} -> {destination}')
    free = os.statvfs(REPO)
    free_bytes = free.f_bavail * free.f_frsize
    if free_bytes < 10 * 1024**3:
        raise RuntimeError(f'free-space reserve below 10 GiB: {free_bytes}')

    started = time.time()
    os.rename(source, destination)
    after = project_migrate.manifest(destination)
    comparable = lambda rows: [
        {k: v for k, v in row.items() if k != 'mtime_ns' or row['type'] != 'dir'}
        for row in rows
    ]
    verified = comparable(before) == comparable(after)
    receipt = {
        'schema': 1,
        'label': slug,
        'old': str(source.relative_to(REPO)),
        'new': str(destination.relative_to(REPO)),
        'started_at': started,
        'completed_at': time.time(),
        'state': 'verified' if verified else 'verification_failed',
        'handle_check': {'tool': 'lsof +D exact input tree', 'open_handles': [], 'returncode': probe.returncode},
        'same_volume': True,
        'free_bytes_at_preflight': free_bytes,
        'entries': len(before),
        'files': sum(row['type'] == 'file' for row in before),
        'logical_bytes': sum(row.get('bytes', 0) for row in before),
        'before': before,
        'after': after,
    }
    OUT.mkdir(parents=True, exist_ok=True)
    (OUT / f'{slug}.json').write_text(json.dumps(receipt, indent=2) + '\n')
    if not verified:
        raise RuntimeError(f'conservation mismatch for {slug}; see receipt')
    return {k: receipt[k] for k in ('label', 'old', 'new', 'entries', 'files', 'logical_bytes', 'state')}

if __name__ == '__main__':
    print(json.dumps(move_one(sys.argv[1]), ensure_ascii=False), flush=True)
