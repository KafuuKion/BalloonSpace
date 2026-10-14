#!/usr/bin/env python3
"""Review exact completed small/cold batches and reduce repeated guard scans.

Only already reviewed leaf snapshots can contribute payloads to a parent batch.
Unlisted non-directory members abort. Native worktree releases are separate.
"""
import json
from pathlib import Path
from migrate import manifest,digest

BASE=Path('~/Documents/Dev/BalloonSpace')
REPORT=BASE/'data/investigations/storage-consolidation-20261014'
REQUEST=REPORT/'root/release-reviewed-ready-stage8-20261014.json'
assert not REQUEST.with_suffix('.plan.json').exists()
req=json.loads(REQUEST.read_text());proofs={p['path']:p['sha256'] for p in req['retained_proofs']};targets={t['path']:t for t in req['targets']}
def rel(p):
 p=Path(p);return str(p.relative_to(BASE)) if p.is_absolute() else str(p)
def pin(p):
 p=BASE/rel(p);assert p.is_file() and not p.is_symlink() and not p.resolve().is_relative_to(BASE/'__deprecated')
 proofs[rel(p)]=digest(p)
prefixes=('__deprecated/nested-reviewed-20261014/','__deprecated/nested-build-evidence-reviewed-20261014/',
          '__deprecated/archive-all-items-reviewed-20261014/','__deprecated/archive-reviewed-20261014/connected496-profile-20261014/',
          '__deprecated/archive-reviewed-20261014/ordinary-material-cold-output-20261014/','__deprecated/root-restoration-duplicates-20261014/')
for f in sorted((REPORT/'root').glob('*.json')):
 try:d=json.loads(f.read_text())
 except (ValueError,OSError):continue
 if not isinstance(d,dict) or d.get('state')!='verified' or not d.get('new'):continue
 new=rel(d['new']);p=BASE/new
 if not new.startswith(prefixes) or not (p.exists() or p.is_symlink()):continue
 assert manifest(p)==d['after'],'Changed completed move '+new
 pin(f);targets[new]=dict(path=new,move_receipt=rel(f),move_receipt_sha256=digest(f),classification='Completed reviewed cold source, exact duplicate, successful restoration copy or empty generated shell; persistent independent recovery/value proof outside disposable boundary.')

# The Kafuu parent deliberately contains its three subsequently added restore
# tests. Match the complete union of the original receipt and each child receipt.
kaf=BASE/'__deprecated/archive-reviewed-20261014/kafuuairv-gzip-duplicate-20261014'
if kaf.exists():
 expected={};kaf_receipts=[]
 for f in (REPORT/'root').glob('retire-reviewed-kafuuairv-*.json'):
  d=json.loads(f.read_text());new=BASE/rel(d['new'])
  if not new.is_relative_to(kaf):continue
  prefix=str(new.relative_to(kaf));prefix='' if prefix=='.' else prefix
  for row in d['after']:
   key=prefix+('/'+row['path'] if row['path']!='.' and prefix else row['path'] if row['path']!='.' else '')
   expected[key or '.']=row
  pin(f);kaf_receipts.append(rel(f))
 actual=manifest(kaf);assert {r['path'] for r in actual}==set(expected),'Unreviewed Kafuu member'
 for row in actual:
  old=expected[row['path']]
  for k in ('type','mode','uid','gid','target','bytes','sha256'):
   if k in old:assert row.get(k)==old[k]
 targets[rel(kaf)]={'path':rel(kaf),'classification':'All 308 payload members independently match retained canonical XZ; gzip-only original capture manifest sidecar retained; three complete extraction tests are reproducible. Original gzip carrier differs intentionally; no bit-exact carrier-restoration claim.','reviewed_move_receipts':kaf_receipts}
 pin(BASE/'data/exports/kafuuairv-storage-inventory-20261011/task-evidence-preservation-20261011.tar.xz')

for folder in ('report/archive-preservation-review','report/archive-all-items','report/nested-cold'):
 for p in (REPORT/folder).iterdir():
  if p.is_file() and p.suffix in ('.json','.md','.xz'):pin(p)
for p in (BASE/'data/archives').iterdir():
 if not p.is_dir() or not p.name.startswith(('nested-','archive-reviewed-','archive-all-items-unique-')):continue
 v=p/'verification.json'
 if not v.is_file():continue
 d=json.loads(v.read_text());assert d['full_restore'] and d['xz_integrity'] and d['member_hash_verification']
 for f in p.iterdir():
  if f.is_file():pin(f)
for controls in (BASE/'data/archives/ordinary-material-activation-caches-20261014',REPORT/'prevention/xattr-rehearsals/ordinary-material-xattr-rehearsal-relative-20261014'):
 for p in controls.iterdir():
  if p.is_file():pin(p)

# A completed, released independent timing owner conserved its compact input,
# result, archive and Drive readback; verify every moved row before inclusion.
native=BASE/'data/investigations/notes-core-native-20261014'
d=json.loads((native/'COMPLETED.json').read_text());assert d['reservationReleased'] and d['verifiedPreservation'] and d['allOwnedProcessesExited']
ret=json.loads((native/'retirement.json').read_text());batch=BASE/ret['batch']
if batch.exists():
 pin(native/'retirement.json');pin(native/'COMPLETED.json')
 for p in (native/'recovery').iterdir():
  if p.is_file():pin(p)
 targets[ret['batch']]={'path':ret['batch'],'classification':'Released independent Notes Core task reproducible compiler products and successful recovery-test copies; exact three input packets, persisted commands and verified 64-member Drive recovery remain outside this boundary.'}

# Collapse only complete known owner namespaces. Each resulting payload path is
# covered by a reviewed leaf snapshot; intervening empty generated directories
# carry no recovery value. No unknown file/link/FIFO may be included.
groups={}
for name,target in targets.items():
 parts=Path(name).parts
 if parts[1] in ('export-cache-b-reviewed-20261014','export-cache-a2-reviewed-20261014'):
  group='/'.join(parts[:3])
 elif parts[1]=='export-cache-reviewed-20261014' and parts[2] not in ('data','restore-proofs'):
  group='/'.join(parts[:3])
 elif parts[1] in ('nested-reviewed-20261014','nested-build-evidence-reviewed-20261014','archive-all-items-reviewed-20261014','root-restoration-duplicates-20261014'):
  group='/'.join(parts[:2])
 else:group=name
 groups.setdefault(group,[]).append(target)
result=[];conservation=[]
for name,leaves in groups.items():
 root=BASE/name;known={}
 for t in leaves:
  leaf=BASE/t['path'];prefix=str(leaf.relative_to(root));prefix='' if prefix=='.' else prefix
  for r in manifest(leaf):
   key=prefix+('/'+r['path'] if r['path']!='.' and prefix else r['path'] if r['path']!='.' else '')
   key=key or '.'
   if key in known:assert known[key]==r
   known[key]=r
 whole=manifest(root)
 for r in whole:
  if r['path'] in known:
   prior=known[r['path']]
   assert all(r.get(k)==v for k,v in prior.items() if k!='path'),'Changed reviewed leaf within collapsed group'
  else:assert r['type']=='dir','Unreviewed payload inside completed namespace '+name+'/'+r['path']
 result.append({'path':name,'classification':'Complete union of individually reviewed leaf snapshots; only generated ancestor/empty directories added. Every valuable payload is conserved outside __deprecated.','reviewed_leaf_targets':leaves})
 conservation.append({'path':name,'leaf_count':len(leaves),'entries':len(whole),'logical_bytes':sum(r.get('bytes',0) for r in whole)})
req.update(targets=result,retained_proofs=[{'path':p,'sha256':sha} for p,sha in proofs.items()],scope='Exact completed A/B/A2, old preserved cold batches, nested fixtures/build evidence, old Root restoration duplicates and released Notes Core scratch. Native historical/recovery releases excluded.',collapsed_review=conservation)
REQUEST.write_text(json.dumps(req,indent=2)+'\n');print(json.dumps({'targets':len(result),'leaf_snapshots':len(targets),'proofs':len(proofs),'logical_bytes':sum(r['logical_bytes'] for r in conservation)}))
