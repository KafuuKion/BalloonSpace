#!/usr/bin/env python3
"""Restore one reviewed BSD file flag on the generated restoration copy."""
import json, os, sys
from pathlib import Path
root=Path(sys.argv[1]).resolve();data=json.loads((Path(__file__).parent/'flags.json').read_text())
for row in data['entries']:
 p=(root/row['member']).resolve();assert p.is_relative_to(root) and p.is_file()
 os.chflags(p,row['st_flags'],follow_symlinks=False);assert p.lstat().st_flags==row['st_flags']
print('Reviewed UF_HIDDEN flag restored and verified on generated copy.')
