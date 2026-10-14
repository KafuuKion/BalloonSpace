#!/usr/bin/env python3
"""Move only full-proof connected496 sources and restoration fixtures to exact deprecated boundary."""
import json,subprocess
from pathlib import Path
BASE=Path('~/Documents/Dev/BalloonSpace')
ROOT=BASE/'data/investigations/storage-consolidation-20261014/root'
helper=ROOT/'migrate.py'
source=BASE/'data/archives/preservation-review-20261014/connected496-cpu-profile-20261011-0143'
proof=BASE/'data/investigations/storage-consolidation-20261014/report/archive-preservation-review/connected496-full-restoration-proof.json'
assert json.loads(proof.read_text())['full_restore_matches_source_bytes_owner_mode_mtime_ns']
# Lsof must be empty immediately before the only meaningful source move.
l=subprocess.run(['lsof','+D',str(source)],capture_output=True,text=True)
lines=[x for x in l.stdout.splitlines() if x.strip()]
assert len(lines)<=1 and not l.stderr.strip(), 'source has open handles or lsof failed'
boundary=BASE/'__deprecated/archive-reviewed-20261014/connected496-profile-20261014'
moves=[]
def add(src,rel,label):
    s=BASE/src if not Path(src).is_absolute() else Path(src)
    d=boundary/rel
    moves.append((s,d,label))
add(source,'source','retire-reviewed-connected496-source-20261014')
add('data/investigations/storage-consolidation-20261014/root/restoration/connected496-full-restore-20261014','full-restore-test','retire-reviewed-connected496-fullrestore-20261014')
add('data/investigations/storage-consolidation-20261014/root/restoration/connected496-archive-input-20261014','archive-input-fixture','retire-reviewed-connected496-archive-input-20261014')
for i in range(1,9):
    label=f'archive-reviewed-connected496-profile-20261014-{i:02d}' if i<=7 else 'archive-reviewed-connected496-metadata-20261014-08'
    restore=BASE/'data/investigations/storage-consolidation-20261014/root/restoration'/label
    add(restore,f'part-restore-tests/{label}',f'retire-reviewed-connected496-restore-{i:02d}-20261014')
for s,d,label in moves:
    assert s.exists() or s.is_symlink(),s
    assert not d.exists() and not d.is_symlink(),d
    print('MOVE_START',label,str(s.relative_to(BASE)) if s.is_relative_to(BASE) else str(s),flush=True)
    p=subprocess.run(['python3',str(helper),str(s),str(d),label],cwd=BASE,text=True,capture_output=True)
    if p.returncode:
        print('MOVE_FAILED',label,p.stdout[-1000:],p.stderr[-2000:],flush=True);raise SystemExit(p.returncode)
    print('MOVE_DONE',p.stdout.strip(),flush=True)
print('ALL_VERIFIED_MOVES',len(moves),flush=True)
