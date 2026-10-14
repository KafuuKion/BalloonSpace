#!/usr/bin/env python3
"""Repair live Python path roots after the assigned topic-tree relocations."""
import hashlib
import json
import re
from pathlib import Path

REPO = Path('~/Documents/Dev/BalloonSpace')
OUT = REPO / 'data/investigations/storage-consolidation-20261014/report/structure/migration'
SLUGS = [
    'application-energy-ui-2026-10-01', 'build-layout-correction-2026-10-01',
    'd1-d2-product-regression-2026-10-01', 'd1-product-implementation-preparation-2026-10-01',
    'd1-rope-interaction-audit-2026-10-01', 'd1-window-edge-product-2026-10-01',
    'd2-product-integration-2026-10-01', 'edr-compatibility-fix-2026-10-01',
    'edr-product-fix-preparation-2026-10-01', 'menu-bar-icon-missing-2026-10-01',
    'menu-bar-user-guide-2026-10-01', 'n4-f4-validation-preparation-2026-10-01',
    'nonperformance-product-regression-2026-10-01', 'notes-current-asset-neck-ssf-plan-2026-10-01',
    'notes-linux-external-handoff-2026-10-01', 'refactor-followup-preparation-2026-10-01',
    'refactor-nil-benchmark-preparation-2026-10-01', 'rope-and-settings-entry-regression-2026-10-01',
    'rope-nonperformance-followup-2026-10-01', 'source-handoff-2026-10-01',
    'svg-import-foundation-2026-10-01', 'svg-import-preview-2026-10-01',
    'svg-parser-sharing-2026-10-01',
]
FROZEN_PARTS = {
    'runs', 'payload', 'frozen', 'baseline', 'baseline-tool', 'backend-baseline',
    'integrated-fixture-correction-before', 'source', 'candidate', 'candidates',
    'local-builds', 'root-reviewed-tests', 'exports',
}
ROOT_ASSIGN = re.compile(r'^(\s*(?:ROOT|root|PROJECT|REPO|REPO_ROOT)\s*=.*)$')
PARENTS = re.compile(r'(\.parents\[)(\d+)(\])')

def sha(data: bytes) -> str:
    return hashlib.sha256(data).hexdigest()

def repair(path: Path) -> dict:
    old_bytes = path.read_bytes()
    old = old_bytes.decode('utf-8')
    lines = old.splitlines(keepends=True)
    changes = []
    for i, line in enumerate(lines):
        if ROOT_ASSIGN.match(line):
            changed_line, n = PARENTS.subn(lambda m: f'{m.group(1)}{int(m.group(2)) + 1}{m.group(3)}', line)
            if n:
                changes.append({'line': i + 1, 'kind': 'root_ancestor_index', 'old': line.rstrip('\n'), 'new': changed_line.rstrip('\n')})
                lines[i] = changed_line
            # Special case: the root was derived by walking from the topic root.
            raw = lines[i]
            newline = '\r\n' if raw.endswith('\r\n') else ('\n' if raw.endswith('\n') else '')
            body = raw[:-len(newline)] if newline else raw
            if re.fullmatch(r'\s*ROOT\s*=\s*OUT\.parent\.parent\s*', body):
                changed_line = re.sub(r'OUT\.parent\.parent\s*$', 'OUT.parent.parent.parent', body) + newline
                changes.append({'line': i + 1, 'kind': 'root_ancestor_chain', 'old': body, 'new': changed_line.rstrip('\r\n')})
                lines[i] = changed_line
    updated = ''.join(lines)
    moved_literals = []
    for slug in SLUGS:
        old_path = f'data/{slug}'
        # Preserve a boundary so a slug prefix cannot rewrite a different name.
        updated, n = re.subn(re.escape(old_path) + r'(?=[/\\\s\"\'`)]|$)', f'data/investigations/{slug}', updated)
        if n:
            moved_literals.append(slug)
    if updated == old:
        return {}
    path.write_bytes(updated.encode('utf-8'))
    return {
        'path': str(path.relative_to(REPO)), 'sha256_before': sha(old_bytes),
        'sha256_after': sha(path.read_bytes()), 'changes': changes,
        'moved_path_literals': moved_literals,
    }

def is_historical_attempt(rel: Path) -> bool:
    return any(
        part.startswith('failed-attempt')
        or part.startswith('initial-build')
        or part == 'host-intrinsic-size-attempt'
        for part in rel.parts
    )

def main():
    receipts = []
    for slug in SLUGS:
        root = REPO / 'data/investigations' / slug
        for path in sorted(root.rglob('*.py')):
            rel = path.relative_to(root)
            if FROZEN_PARTS.intersection(rel.parts) or path.name == 'old_path_child_runner.py' or is_historical_attempt(rel):
                continue
            result = repair(path)
            if result:
                receipts.append(result)
    report = {
        'schema': 1,
        'scope': 'live Python project-root/path references within the 23 moved topic trees only',
        'frozen': 'No run logs, manifests, source snapshots, payload/frozen/baseline copies, or old patches were rewritten.',
        'files_changed': len(receipts),
        'files': receipts,
    }
    (OUT / 'live-path-repairs.json').write_text(json.dumps(report, indent=2, ensure_ascii=False) + '\n')
    print(json.dumps({'files_changed': len(receipts), 'report': str((OUT / 'live-path-repairs.json').relative_to(REPO))}, ensure_ascii=False))

if __name__ == '__main__':
    main()
