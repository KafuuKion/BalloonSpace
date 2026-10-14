#!/usr/bin/env python3
"""Restore manifest-pinned nanosecond mtimes after xz archive extraction."""
import json, os, sys
from pathlib import Path
manifest = json.loads((Path(__file__).parent / 'source-manifest.json').read_text())
root = Path(sys.argv[1]).resolve()
entries = []
for item in manifest['items']:
    member = Path(item['member_root'])
    base = (root / member).resolve()
    if not base.is_relative_to(root):
        raise SystemExit(f'unsafe member root: {member}')
    for row in item['manifest']:
        rel = Path(row['path'])
        path = base if str(rel) == '.' else base / rel
        if not path.resolve().is_relative_to(root):
            raise SystemExit(f'unsafe manifest path: {path}')
        entries.append((len(path.parts), path, row['mtime_ns']))
for _, path, mtime_ns in sorted(entries, reverse=True):
    st = path.lstat()
    os.utime(path, ns=(st.st_atime_ns, mtime_ns), follow_symlinks=False)
print(f'Restored exact nanosecond mtimes for {len(entries)} entries.')
