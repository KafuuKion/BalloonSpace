#!/usr/bin/env python3
"""Sequentially finish the assigned export-cache queue with per-batch proof gates."""
import hashlib
import json
import subprocess
import sys
from pathlib import Path

BASE = Path('~/Documents/Dev/BalloonSpace')
REPORT = BASE / 'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-b-20261014'
PLAN = json.loads((REPORT / 'execution-plan.json').read_text())['batch_plan']
ARCHIVE = REPORT / 'archive_batch.py'
MOVE = REPORT / 'custom_move_pending.py'
OWNERSHIP = REPORT / 'topic-ownership.json'

def topic_owner(topic):
    if not OWNERSHIP.exists():
        return 'B'
    registry = json.loads(OWNERSHIP.read_text())
    if registry.get('schema') != 1 or not isinstance(registry.get('owners'), dict):
        raise SystemExit(f'Invalid topic ownership registry; refusing to mutate: {OWNERSHIP}')
    owner = registry['owners'].get(topic, 'B')
    if owner not in ('B', 'A2'):
        raise SystemExit(f'Invalid owner {owner!r} for {topic}; refusing to mutate')
    return owner

def label_for(batch):
    topic = batch['topic'].split('/')[-1]
    return f"export-cache-b-{topic[:42]}-b{batch['batch_sequence']:02d}-{hashlib.sha256((batch['topic']+str(batch['batch_sequence'])).encode()).hexdigest()[:7]}"

def run(path, index):
    print(f'RUN {path.name} {index}', flush=True)
    result = subprocess.run([sys.executable, str(path), str(index)], cwd=BASE)
    if result.returncode:
        raise SystemExit(f'FAILED {path.name} {index}: exit={result.returncode}')

for i, batch in enumerate(PLAN):
    if batch['logical_bytes'] == 0:
        print(f'SKIP zero-byte grouped placeholder index={i}', flush=True)
        continue
    # The worker-owned active-material archive has already been adopted and disposed by B.
    if batch['topic'].endswith('/active-material-capture-native-2026-10-08'):
        print('SKIP already adopted active-material batch index=0', flush=True)
        continue
    owner = topic_owner(batch['topic'])
    if owner != 'B':
        print(f'DEFERRED index={i} topic={batch["topic"]} owner={owner}', flush=True)
        continue
    status = REPORT / f'batch-{label_for(batch)}.json'
    if status.exists() and json.loads(status.read_text()).get('state') == 'completed':
        continue
    run(ARCHIVE, i)
    state = json.loads(status.read_text()).get('state')
    if state == 'verified_pending_move':
        run(MOVE, i)
        state = json.loads(status.read_text()).get('state')
    if state != 'completed':
        raise SystemExit(f'Not complete after proof/move at index={i}: {state}')
    print(f'COMPLETE index={i} label={label_for(batch)}', flush=True)

print('ALL_ASSIGNED_EXECUTION_BATCHES_COMPLETED', flush=True)
