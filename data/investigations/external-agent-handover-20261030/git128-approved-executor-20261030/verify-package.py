#!/usr/bin/env python3
import hashlib,json,pathlib
p=pathlib.Path(__file__).resolve().parent
for name,expected in json.loads((p/'SHA256SUMS.json').read_text()).items():
 f=p/name
 if not f.is_file() or f.is_symlink() or hashlib.sha256(f.read_bytes()).hexdigest()!=expected:
  raise SystemExit('Package changed or missing: '+name)
print('Package SHA256 verified; this is not a native Git preflight or deletion.')
