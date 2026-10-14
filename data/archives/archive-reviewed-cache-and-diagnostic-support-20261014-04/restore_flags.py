#!/usr/bin/env python3
"""Restore reviewed BSD flags to exact generated files only."""
import json, os, sys
from pathlib import Path
root = Path(sys.argv[1]).resolve()
data = json.loads((Path(__file__).parent / 'flags.json').read_text())
for row in data['entries']:
    path = (root / row['member']).resolve()
    assert path.is_relative_to(root) and path.is_file()
    os.chflags(path, row['st_flags'], follow_symlinks=False)
    assert path.lstat().st_flags == row['st_flags']
print(f"Restored and verified {len(data['entries'])} reviewed BSD flags on generated files.")
