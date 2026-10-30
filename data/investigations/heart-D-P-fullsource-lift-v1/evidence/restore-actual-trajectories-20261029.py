#!/usr/bin/env python3
"""Restore exact retired trajectory files from the preserved input ZIP, without clobber."""
import hashlib, json, os, pathlib, stat, sys, zipfile
here = pathlib.Path(__file__).resolve().parent
base = here.parent
receipt = json.loads((here / 'cleanup-actual-trajectories-20261029.json').read_text())
carrier = base / receipt['carrier']
with carrier.open('rb') as f:
    if hashlib.file_digest(f, 'sha256').hexdigest() != receipt['carrier_sha256']:
        raise SystemExit('Carrier hash mismatch')
root = pathlib.Path(sys.argv[1]).resolve() if len(sys.argv) == 2 else base / 'inputs/actual'
if not root.is_dir():
    raise SystemExit('Restore root must be an existing directory')
rows = receipt['rows']
if any((root / r['path']).exists() for r in rows):
    raise SystemExit('Destination exists; refusing to overwrite')
if any(r['uid'] != os.getuid() or r['gid'] != os.getgid() for r in rows):
    raise SystemExit('Run as original UID/GID')
with zipfile.ZipFile(carrier) as z:
    for r in rows:
        p = root / r['path']
        if r['type'] == 'directory':
            p.mkdir(parents=True, exist_ok=False)
        else:
            h = hashlib.sha256()
            with z.open(r['path']) as source, p.open('xb') as out:
                for chunk in iter(lambda: source.read(1048576), b''):
                    out.write(chunk); h.update(chunk)
            if h.hexdigest() != r['sha256']:
                raise SystemExit('Member hash mismatch: ' + r['path'])
            os.chmod(p, r['mode']); os.utime(p, ns=(r['mtime_ns'], r['mtime_ns']))
for r in reversed(rows):
    if r['type'] == 'directory':
        p = root / r['path']; os.chmod(p, r['mode']); os.utime(p, ns=(r['mtime_ns'], r['mtime_ns']))
print('Restored and hash-verified', sum(r['type'] == 'file' for r in rows), 'files')
