#!/usr/bin/env python3
"""Apply no patches and compile nothing; dry-run active red controls against a frozen source copy."""
import argparse
import csv
import hashlib
import json
from pathlib import Path
import re
import shutil
import subprocess
import tempfile

parser = argparse.ArgumentParser()
parser.add_argument('--output', type=Path, required=True)
args = parser.parse_args()
root = Path(__file__).resolve().parents[2]
prototype = root / 'data/investigations/rehaul-2026-09/behavior-prototype'
registry = prototype / 'phase3-integration-bfd-2026-09-24/math'
if not (registry / 'red-registry.tsv').is_file():
    parser.error('Historical registry missing: ' + str(registry / 'red-registry.tsv') + '; historical Git source: a81a3a732f6633d500de2555be1d8ee6a5713b74^:data/investigations/rehaul-2026-09/behavior-prototype/phase3-integration-bfd-2026-09-24/math/red-registry.tsv')
rows = list(csv.DictReader((registry / 'red-registry.tsv').open(), delimiter='\t'))
active = [r for r in rows if '【退役Q77】' not in r['diff重生'] and r.get('状态', 'active') != 'retired']
frozen = Path(tempfile.mkdtemp(prefix='balloon-red-layout-preflight-'))
targets = set()
for row in active:
    patch = registry / f"red-{row['新编号']}.diff"
    if patch.exists():
        targets.update(re.findall(r'^\+\+\+ b/(.*)$', patch.read_text(), re.M))
sha = {}
for name in targets:
    source = prototype / name
    dest = frozen / name
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, dest)
    sha[name] = hashlib.sha256(source.read_bytes()).hexdigest()
results = []
for row in active:
    patch = registry / f"red-{row['新编号']}.diff"
    if not patch.exists():
        results.append({'red': row['新编号'], 'exit_code': 2, 'output': 'missing diff'})
        continue
    result = subprocess.run(['patch', '--dry-run', '-s', '-p1', '-i', str(patch)], cwd=frozen, text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
    results.append({'red': row['新编号'], 'exit_code': result.returncode, 'output': result.stdout.strip().replace('\n', ' | ')})
args.output.parent.mkdir(parents=True, exist_ok=True)
with args.output.open('w') as handle:
    writer = csv.DictWriter(handle, fieldnames=['red', 'exit_code', 'output'], delimiter='\t')
    writer.writeheader()
    writer.writerows(results)
meta = {'active_count': len(active), 'failed': [r['red'] for r in results if r['exit_code']], 'frozen_directory': str(frozen), 'source_sha256': sha, 'source_changed_during_check': [n for n in targets if hashlib.sha256((prototype / n).read_bytes()).hexdigest() != sha[n]]}
args.output.with_suffix('.json').write_text(json.dumps(meta, indent=2) + '\n')
print(json.dumps({k: v for k, v in meta.items() if k not in ['source_sha256', 'frozen_directory']}))
