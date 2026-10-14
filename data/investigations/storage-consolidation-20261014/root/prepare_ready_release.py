#!/usr/bin/env python3
"""Prepare a bounded review request from completed owner conservation receipts.

This task-only helper never deletes. The coordinating owner reviews the concrete
request and executes its separately frozen plan. Incomplete receipts are skipped.
"""
import argparse, json
from pathlib import Path
from migrate import manifest, digest

BASE=Path('~/Documents/Dev/BalloonSpace')
REPORT=BASE/'data/investigations/storage-consolidation-20261014'
AUTH=REPORT/'root/user-release-space-approval-20261014.json'

def relative(p):
 p=Path(p)
 return str(p.relative_to(BASE)) if p.is_absolute() else str(p)

def move_rows(d):
 result=[]
 for k in ('moves','source_moves','source_snapshot_moves'):
  if isinstance(d.get(k),list):result+=d[k]
 for k in ('restore_copy_move','restore_copy_disposition'):
  if isinstance(d.get(k),dict):result.append(d[k])
 for row in result:
  row['from']=row.get('from',row.get('source',row.get('original')))
  row['to']=row.get('to',row.get('destination',row.get('deprecated')))
 return result

def compare_body(rows, expected):
 a={r['path']:r for r in rows};b={r['path']:r for r in expected}
 assert a.keys()==b.keys(),'Restoration/source inventory differs'
 for path,r in b.items():
  for k in ('type','mode','uid','gid','target','bytes','sha256'):
   if k in r:assert a[path].get(k)==r[k],f'Member differs: {path} {k}'

parser=argparse.ArgumentParser();parser.add_argument('label');args=parser.parse_args()
proofs={};targets={};owners=[]
def pin(p):
 p=BASE/relative(p)
 assert p.is_file() and not p.is_symlink() and not p.is_relative_to(BASE/'__deprecated')
 proofs[relative(p)]=digest(p)

move_receipts={}
for f in (REPORT/'root').glob('*.json'):
 try:d=json.loads(f.read_text())
 except (ValueError,OSError):continue
 if isinstance(d,dict) and d.get('state')=='verified' and d.get('new'):
  move_receipts[relative(d['new'])]=(f,d)

def add_target(row, item=None, source_manifest=None):
 old=row.get('from',row.get('source'));dest=relative(row.get('to',row.get('destination')))
 p=BASE/dest
 if not p.exists() and not p.is_symlink():return
 assert dest.startswith('__deprecated/')
 current=manifest(p)
 target={'path':dest,'classification':'Conserved inactive source or reproducible full restoration copy; exact archive and proof survive outside disposable boundary.'}
 if item:
  compare_body(current,item['manifest'])
  if relative(old)==relative(item['source']):
   assert current==item['manifest'],'Source metadata changed from conserved manifest'
   target.update(source_manifest=relative(source_manifest),manifest_source=item['source'])
 if dest in move_receipts:
  f,d=move_receipts[dest]
  assert current==d['after'],'Supported move snapshot changed'
  pin(f);target.update(move_receipt=relative(f),move_receipt_sha256=digest(f))
 targets[dest]=target

adir=REPORT/'report/data-lifecycle/export-cache-lifecycle-20261014'
for f in sorted(adir.glob('*disposition*.json')):
 d=json.loads(f.read_text())
 if not d.get('archive'):continue
 rows=move_rows(d)
 if not any((BASE/relative(r.get('to',r.get('destination')))).exists() for r in rows):continue
 archive=BASE/d['archive'];assert digest(archive)==d['archive_sha256']
 controls=archive.parent;sm=controls/'source-manifest.json';v=json.loads((controls/'verification.json').read_text())
 assert v['full_restore'] and v['xz_integrity'] and v['member_hash_verification'] and v['sha256']==d['archive_sha256']
 items=json.loads(sm.read_text())['items']
 pin(f)
 for p in controls.iterdir():
  if p.is_file():pin(p)
 for k,val in d.items():
  if isinstance(val,str) and val.startswith('data/') and (BASE/val).is_file():pin(val)
 for row in rows:
  old=relative(row.get('from',row.get('source')))
  item=next((i for i in items if relative(i['source'])==old),None)
  if item is None and row.get('kind') in ('restore','limited-restore'):
   item=next((i for i in items if old.endswith('/'+i['member_root'])),None)
  add_target(row,item,sm)
  if item is None and row.get('kind') not in ('restore-metadata','limited-archive','limited-restore-metadata'):
   dest=relative(row.get('to',row.get('destination')))
   if dest in targets:
    targets[dest]['restoration_source_manifest']=relative(sm)
    if d['label']=='selected-dry-lifecycle-identity-build-20261014':
     targets[dest]['restoration_member_prefix']='data/exports/selected-dry-app-full-native-r1-sol-20261012/work/lifecycle-identity-r1'
 owners.append(relative(f))

bdirs=[REPORT/'report/data-lifecycle'/name for name in ('export-cache-b-20261014','export-cache-a2-20261014')]
for f in sorted(p for bdir in bdirs for p in bdir.glob('batch-*.json')):
 d=json.loads(f.read_text())
 if d.get('state')!='completed':continue
 rows=d.get('moves',[])
 if d.get('custom_disposition'):
  custom=BASE/d['custom_disposition'];pin(custom);rows=json.loads(custom.read_text())['moves']
 if not any((BASE/relative(r['to'])).exists() for r in rows):continue
 if d.get('archive'):archive=BASE/d['archive']
 else:archive=BASE/'data/archives/active-material-native-cache-trees-20261014/active-material-native-cache-trees-20261014.tar.xz'
 assert digest(archive)==d['archive_sha256']
 controls=archive.parent;sm=controls/'source-manifest.json';items=json.loads(sm.read_text())['items']
 v=json.loads((controls/'verification.json').read_text());assert v['full_restore'] and v['xz_integrity'] and v['member_hash_verification'] and v['sha256']==d['archive_sha256']
 pin(f)
 for p in controls.iterdir():
  if p.is_file():pin(p)
 for row in rows:
  old=relative(row['from'])
  item=next((i for i in items if relative(i['source'])==old),None)
  if item is None:
   # Each moved restore subtree is an exact member-root extraction of one item.
   item=next((i for i in items if old.endswith('/'+i['member_root'])),None)
  assert item is not None,'No conserved source/restore item for '+old
  add_target(row,item,sm)
 owners.append(relative(f))

# Three post-proof sidecars were deliberately put into a new namespace instead
# of recreating targets already removed by the previous frozen deletion plan.
for f in [adir/'remaining-restore-metadata-disposition.json',
          REPORT/'report/data-lifecycle/export-cache-b-20261014/remaining-restore-metadata-disposition.json']:
 if f.is_file():
  d=json.loads(f.read_text())
  for row in move_rows(d):
   dest=BASE/relative(row['to'])
   if not (dest.exists() or dest.is_symlink()):continue
   if dest.is_file() and row.get('sha256'):assert digest(dest)==row['sha256']
   pin(f)
   if row.get('label'):
    controls=BASE/'data/archives'/row['label']
    for p in controls.iterdir():
     if p.is_file():pin(p)
   add_target(row)

# The Drive transfer staging set was checked against every retained source range,
# control SHA and successful remote readback before the supported same-volume move.
f=REPORT/'root/move-verified-drive-transfer-staging-20261014.json'
if f.is_file():
 d=json.loads(f.read_text());p=BASE/relative(d['new'])
 if p.exists():
  add_target({'from':d['old'],'to':d['new']})
  for n in ('staging-inventory.json','reassembly-manifest.json','drive-backup-receipt.json','README.md'):
   pin(REPORT/'report/drive-backup'/n)
  for n in ('shared-worktree-history.bundle','unique-working-values.tar.xz'):
   pin(BASE/'data/archives/worktree-conservation-20261014'/n)
  pin(BASE/'data/archives/ordinary-material-activation-caches-20261014/ordinary-material-activation-caches-20261014.tar.xz')

assert targets,'No completed ready targets'
request=dict(schema=1,root_review_complete=True,authorization_sha256=digest(AUTH),targets=list(targets.values()),
 retained_proofs=[{'path':p,'sha256':sha} for p,sha in proofs.items()],scope='Exact completed A/B cold source and restoration batches plus remotely verified redundant transfer staging; no worktree recovery or active task paths.',owner_receipts=owners)
p=REPORT/'root'/f'{args.label}.json';assert not p.exists();p.write_text(json.dumps(request,indent=2)+'\n')
print(json.dumps({'request':relative(p),'targets':len(targets),'retained_proofs':len(proofs),'owner_receipts':len(owners)}))
