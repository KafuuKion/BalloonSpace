#!/usr/bin/env python3
"""Move reviewed all-items candidates only after fresh conservation checks."""
from pathlib import Path
import hashlib,json,os,stat,subprocess,sys

BASE=Path('~/Documents/Dev/BalloonSpace')
REPORT=BASE/'data/investigations/storage-consolidation-20261014/report/archive-all-items'
ROOT=BASE/'data/investigations/storage-consolidation-20261014/root'
PLAN=json.loads((REPORT/'disposition-move-plan.json').read_text())
AUDIT=json.loads((REPORT/'archive-all-items.json').read_text())
PROOF=json.loads((REPORT/'unique-capsule-full-metadata-proof.json').read_text())
MIGRATE=ROOT/'migrate.py'
DEP=BASE/'__deprecated/archive-all-items-reviewed-20261014'
assert not DEP.exists()
for command in (['lsof','+D',str(BASE/'data/archives/behavior-prototype')],
                ['lsof','+D',str(BASE/'data/archives/unified-single-ball')],
                ['lsof',str(BASE/'data/archives/.DS_Store')]):
 check=subprocess.run(command,capture_output=True,text=True)
 assert check.returncode in {0,1} and not check.stdout.strip() and not check.stderr.strip(),(command,check.returncode,check.stdout,check.stderr)

def sha(path):
 h=hashlib.sha256()
 with open(path,'rb') as f:
  for b in iter(lambda:f.read(1024*1024),b''):h.update(b)
 return h.hexdigest()
def move(src_rel,dst_rel,label):
 src=BASE/src_rel;dst=BASE/dst_rel
 assert src.exists() and not dst.exists(),(src,dst)
 p=subprocess.run([sys.executable,str(MIGRATE),str(src),str(dst),label],capture_output=True,text=True)
 if p.returncode:
  raise RuntimeError(f'migrate failed for {src_rel}: {p.stderr[-3000:]}')
 result=json.loads(p.stdout.strip().splitlines()[-1])
 assert result.get('verified') is True,result
 return {'label':label,'receipt':str((ROOT/(label+'.json')).relative_to(BASE)),'old':src_rel,'new':dst_rel,'files':result['files'],'logical_bytes':result['bytes']}

moved=[]
# Exact-duplicate source copies: each current replacement is rehashed before move.
for i,item in enumerate(PLAN['exact_duplicate_files'],1):
 src=item['source'];p=BASE/src['path']
 assert p.is_file() and p.stat().st_size==src['bytes'] and sha(p)==src['sha256']
 for ref in item['canonical_exact_matches']:
  q=BASE/ref['path'];assert q.is_file() and q.stat().st_size==src['bytes'] and sha(q)==src['sha256'],ref['path']
 assert p.stat().st_mtime_ns==src['mtime_ns'] and stat.S_IMODE(p.stat().st_mode)==int(src['mode'],8)
 label=f'retire-archive-all-items-exact-duplicate-{i:03d}-20261014'
 moved.append(move(src['path'],item['destination'],label))
# Unique cold sources: compare to the full metadata restore proof immediately before staging.
proof_by={x['source']:x for x in PROOF['per_file']}
for i,item in enumerate(PLAN['unique_archived_originals'],1):
 p=BASE/item['source'];pr=proof_by[item['source']]
 assert p.is_file() and p.stat().st_size==item['bytes'] and sha(p)==item['sha256']
 assert p.stat().st_mtime_ns==pr['mtime_ns'] and stat.S_IMODE(p.stat().st_mode)==int(pr['mode'],8)
 label=f'retire-archive-all-items-compressed-source-{i:03d}-20261014'
 moved.append(move(item['source'],item['destination'],label))
# Move uncompressed screen capture into the established investigation topic, retaining all xattrs.
png=PLAN['raw_screen_capture_png'];p=BASE/png['source']['path']
assert p.is_file() and sha(p)==png['source']['sha256'] and p.stat().st_mtime_ns==png['source']['mtime_ns']
moved.append(move(png['source']['path'],png['destination'],'move-archive-all-items-perm-probe-to-investigation-20261014'))
# Finder-only metadata is moved intact into the single root disposable boundary.
ds=PLAN['finder_ds_store'];p=BASE/ds['source']['path']
assert p.is_file() and sha(p)==ds['source']['sha256'] and p.stat().st_mtime_ns==ds['source']['mtime_ns']
moved.append(move(ds['source']['path'],ds['destination'],'retire-archive-all-items-dsstore-20261014'))
# The independent test copy has already passed the full metadata proof; keep its receipt in Dep too.
restore=PROOF['restore_root']
restore_dest='__deprecated/archive-all-items-reviewed-20261014/full-restoration-test-copy'
assert (BASE/restore).is_dir()
moved.append(move(restore,restore_dest,'retire-archive-all-items-full-restore-test-20261014'))
summary={'schema':1,'moved_at_utc':None,'plan':'data/investigations/storage-consolidation-20261014/report/archive-all-items/disposition-move-plan.json','unique_capsule_proof':'data/investigations/storage-consolidation-20261014/report/archive-all-items/unique-capsule-full-metadata-proof.json','move_count':len(moved),'moves':moved,'total_source_logical_bytes':sum(m['logical_bytes'] for m in moved),'verified':True}
from datetime import datetime,timezone
summary['moved_at_utc']=datetime.now(timezone.utc).isoformat()
(REPORT/'move-receipts-summary.json').write_text(json.dumps(summary,indent=2)+'\n')
print(json.dumps({'verified':True,'move_count':len(moved),'logical_bytes':summary['total_source_logical_bytes'],'summary':'move-receipts-summary.json'}))
