#!/usr/bin/env python3
"""xz -9 a completed SHA body pool, restore once, then retire expanded copies."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import time

ap=argparse.ArgumentParser(description=__doc__)
ap.add_argument('pool',type=Path)
ap.add_argument('--resume-restore',type=Path)
args=ap.parse_args()
pool=args.pool.resolve()
base=Path(__file__).resolve().parents[1]
project=base.parents[2]
archive=pool.with_name(pool.name+'.tar.xz')
receipt=pool.with_name(pool.name+'-compression.json')
retired=project/'__deprecated/project-cleanup-20261115/compressed-expanded'/pool.relative_to(base)
if retired.exists() or (archive.exists() and not args.resume_restore): raise SystemExit('No clobber: archive or retired pool exists')
before={str(p.relative_to(pool)):{'size':p.stat().st_size,'mode':p.stat().st_mode,'mtime_ns':p.stat().st_mtime_ns} for p in pool.rglob('*') if p.is_file()}
env=dict(os.environ,COPYFILE_DISABLE='1')
started=time.time()
if not args.resume_restore:
 with archive.open('xb') as out:
     tar=subprocess.Popen(['/usr/bin/tar','-cf','-',pool.name],cwd=pool.parent,stdout=subprocess.PIPE,env=env)
     xz=subprocess.Popen([shutil.which('xz'),'-9','--threads=1','-c'],stdin=tar.stdout,stdout=out)
     tar.stdout.close()
     if xz.wait()!=0 or tar.wait()!=0: raise RuntimeError('compression failed; original retained')
metadata_file=pool.with_name(pool.name+'-member-metadata.json')
metadata_file.write_text(json.dumps(before,indent=2)+'\n')
restore=args.resume_restore or Path(tempfile.mkdtemp(prefix='balloon-cleanup-restore-'))
if not args.resume_restore:
 subprocess.run(['/usr/bin/tar','-xpf',str(archive),'-C',str(restore)],check=True,env=env)
actual=restore/pool.name
after={str(p.relative_to(actual)):{'size':p.stat().st_size,'mode':p.stat().st_mode,'mtime_ns':p.stat().st_mtime_ns} for p in actual.rglob('*') if p.is_file()}
if set(before)!=set(after) or any((before[k]['size'],before[k]['mode'])!=(after[k]['size'],after[k]['mode']) for k in before): raise RuntimeError('restored size/mode or member set differs; original retained')
# BSD tar stores second precision; nanosecond metadata is restored from the sidecar.
for rel,m in before.items():
 os.utime(actual/rel,ns=(m['mtime_ns'],m['mtime_ns']))
if any((actual/k).stat().st_mtime_ns!=v['mtime_ns'] for k,v in before.items()):raise RuntimeError('sidecar timestamp restore failed')
for rel in before:
    p=actual/rel
    if hashlib.sha256(p.read_bytes()).hexdigest()!=(p.stem if p.suffix=='.blob' else p.name): raise RuntimeError('restored body SHA mismatch '+rel)
retired.parent.mkdir(parents=True,exist_ok=True)
os.rename(pool,retired)
restore_retired=retired.with_name(retired.name+'-independent-restore')
os.rename(restore,restore_retired)
record={'completed_utc':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()),'pool':str(pool),'archive':str(archive),'archive_sha256':hashlib.sha256(archive.read_bytes()).hexdigest(),'archive_bytes':archive.stat().st_size,'members':len(before),'logical_member_bytes':sum(x['size'] for x in before.values()),'member_metadata_and_sha256_restore_verified':True,'metadata_sidecar':str(metadata_file),'timestamp_restore':'apply nanosecond mtime from metadata sidecar after tar extraction','retired_expanded':str(retired),'retired_restore':str(restore_retired),'seconds':round(time.time()-started,2),'physical_reclamation_bytes':0,'purge_owner':'user'}
receipt.write_text(json.dumps(record,ensure_ascii=False,indent=2)+'\n')
print(json.dumps(record,ensure_ascii=False),flush=True)
