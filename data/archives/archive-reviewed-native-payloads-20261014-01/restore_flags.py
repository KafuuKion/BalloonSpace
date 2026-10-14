#!/usr/bin/env python3
"""Restore reviewed BSD flags to the generated restoration copy only."""
import os, sys
from pathlib import Path
root=Path(sys.argv[1]).resolve()
path=(root/"data/archives/preservation-review-20261014/app-safe-persistence-source368-20261011-01/.DS_Store").resolve()
assert path.is_relative_to(root) and path.is_file()
expected=32768  # UF_HIDDEN observed on the source .DS_Store; see compact review proof.
os.chflags(path, expected, follow_symlinks=False)
actual=path.lstat().st_flags
assert actual==expected,(actual,expected)
print(f"Restored reviewed st_flags on generated copy: {actual}.")
