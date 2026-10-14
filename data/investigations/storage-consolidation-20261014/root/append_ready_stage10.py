#!/usr/bin/env python3
"""Add proved disposable source/restore boundaries to the concrete Stage10 plan.

No deletion here. Every collapsed namespace must be a union of reviewed leaves;
unknown non-directory payloads abort. Retained proof hashes bind the later action.
"""
import json
from pathlib import Path
from migrate import manifest, digest

BASE=Path('~/Documents/Dev/BalloonSpace')
REPORT=BASE/'data/investigations/storage-consolidation-20261014'
REQUEST=REPORT/'root/release-reviewed-ready-stage10-20261014.json'
assert not REQUEST.with_suffix('.plan.json').exists()
req=json.loads(REQUEST.read_text())
proofs={x['path']:x['sha256'] for x in req['retained_proofs']}
targets={x['path']:x for x in req['targets']}
def rel(p):
 p=Path(p);return str(p.relative_to(BASE)) if p.is_absolute() else str(p)
def pin(p):
 p=BASE/rel(p);assert p.is_file() and not p.is_symlink() and not p.resolve().is_relative_to(BASE/'__deprecated')
 proofs[rel(p)]=digest(p)
def body(actual,expected):
 actual={r['path']:r for r in actual}
 for name,row in expected.items():
  got=actual[name]
  for key in ('type','mode','uid','gid','target','bytes','sha256'):
   if key in row:
    expected_value=row[key]
    if key=='type' and expected_value=='symlink':expected_value='link'
    assert got.get(key)==expected_value,(name,key)
 for name,row in actual.items():
  if name in expected or name=='.':continue
  assert row['type']=='dir' or name.startswith('__'),'Unreviewed extra payload '+name

for f in (REPORT/'root').glob('*.json'):
 try:d=json.loads(f.read_text())
 except (ValueError,OSError):continue
 if not isinstance(d,dict) or d.get('state')!='verified' or not d.get('new'):continue
 name=rel(d['new']);p=BASE/name
 if not (p.exists() or p.is_symlink()):continue
 eligible=name.startswith('__deprecated/archive-reviewed-20261014/') or name in (
  '__deprecated/storage-consolidation-20261014/final-evidence-drive-transfer',
  '__deprecated/storage-consolidation-20261014/final-evidence-restoration-test',
  '__deprecated/storage-consolidation-20261014/unused-notes-timing-reservation')
 if not eligible:continue
 assert manifest(p)==d['after'];pin(f)
 targets[name]=dict(path=name,move_receipt=rel(f),move_receipt_sha256=digest(f),classification='Reviewed reproducible cache, exact duplicate, layout-only link, empty helper incident or successful recovery/transfer test. Durable value and proofs retained outside boundary.')
for p in (REPORT/'report/archive-preservation-review').glob('*.json'):pin(p)
for p in (REPORT/'report/drive-backup').iterdir():
 if p.is_file():pin(p)

# Independent full native recovery review proved these exact two private output
# namespaces disposable; this does not include any managed original checkout.
for boundary,proof,review in (
 ('gid0-archive-restoration-tests','gid0-recovery-materialization-deprecation-proof.json','gid0-recovery-materialization-deprecation-review.json'),
 ('worktree-expanded-metadata','raw-evidence-retirement-proof.json','raw-evidence-retirement-review.json'),
 ('native-git-maintenance-tests','native-maintenance-retirement/relocation-proof.json','native-maintenance-retirement-review.json')):
 f=REPORT/'worktree-lifecycle'/proof;d=json.loads(f.read_text());assert d['pass']
 reviewfile=REPORT/'worktree-lifecycle/recovery-image-review'/review
 rd=json.loads(reviewfile.read_text());assert rd.get('review')=='PASS' and not rd.get('errors')
 name='__deprecated/storage-consolidation-20261014/'+boundary
 assert rel(d['deprecated_boundary'])==name
 if (BASE/name).exists():
  pin(f);pin(reviewfile)
  targets[name]=dict(path=name,classification='Independent native, unique-body and full macOS metadata reconstruction passed. Private test images/raw metadata are reproducible from verified immutable bundles/archives and final evidence packet; original Git administrative records remain protected.')
for p in (BASE/'data/archives/worktree-conservation-20261014').iterdir():
 if p.is_file():pin(p)
pin(REPORT/'worktree-lifecycle/final-evidence-restoration-proof.json')

# Residual owner preserves whole frozen source sets and full restore, then moves
# both. Check both current member maps before freezing any disposal plan.
for folder in (BASE/'data/archives').iterdir():
 vf=folder/'verification.json'
 if not vf.is_file():continue
 d=json.loads(vf.read_text())
 if d.get('schema')!='residual-cold-disposition/v1':continue
 name=d['rootdep_batch']
 if not (BASE/name).exists():continue
 assert d['xz_integrity'] and d['full_archive_member_hash_verification'] and d['actual_full_restore'] and d['source_CAS_before_and_after']
 assert digest(BASE/d['archive'])==d['archive_sha256']
 source=json.loads((folder/'source-manifest.json').read_text())
 expected={x['path']:x for x in source['members']}
 body(manifest(BASE/name/'source-originals'),expected)
 body(manifest(BASE/name/'restore'),expected)
 for p in folder.iterdir():
  if p.is_file():pin(p)
 targets[name]=dict(path=name,classification='Frozen residual evidence and source copies preserved whole by xz-9; every member body and metadata restored and source CAS passed before move. Both disposable originals and actual test extraction are exact conserved sets.')

f=REPORT/'report/data-lifecycle/compiler-census-supplement-20261014/batch-disposition.json'
if f.is_file():
 d=json.loads(f.read_text());assert d['state']=='completed' and d['xz_integrity'] and d['all_member_hashes']
 folder=(BASE/d['archive']).parent;assert digest(BASE/d['archive'])==d['archive_sha256']
 sm=json.loads((folder/'source-manifest.json').read_text());items={x['source']:x for x in sm['items']}
 for row in d['moves']:
  item=items[row['source']];wanted={x['path']:x for x in item['manifest']}
  for key in ('source_disposition','restore_disposition'):
   name=row[key];assert (BASE/name).exists()
   current=manifest(BASE/name);assert {x['path'] for x in current}==set(wanted)
   body(current,wanted)
   targets[name]=dict(path=name,classification='Fresh actual compiler-census residual. Valuable mixed evidence retained whole with full xz/member/real restoration and source CAS proof; source/restore snapshots reviewed individually.')
 pin(f)
 for p in folder.iterdir():
  if p.is_file():pin(p)

groups={}
for name,t in targets.items():
 parts=Path(name).parts
 if parts[1] in ('export-cache-b-reviewed-20261014','export-cache-a2-reviewed-20261014','supplement-census-reviewed-20261014'):
  group='/'.join(parts[:3])
 elif parts[1]=='archive-reviewed-20261014':group='/'.join(parts[:2])
 else:group=name
 groups.setdefault(group,[]).append(t)
result=[];coverage=[]
for name,leaves in groups.items():
 root=BASE/name;known={}
 for t in leaves:
  prefix=str((BASE/t['path']).relative_to(root));prefix='' if prefix=='.' else prefix
  for r in manifest(BASE/t['path']):
   key=prefix+('/'+r['path'] if r['path']!='.' and prefix else r['path'] if r['path']!='.' else '')
   key=key or '.';assert key not in known or known[key]==r;known[key]=r
 whole=manifest(root)
 for r in whole:
  if r['path'] in known:assert all(r.get(k)==v for k,v in known[r['path']].items() if k!='path')
  else:assert r['type']=='dir','Unreviewed payload '+name+'/'+r['path']
 result.append(dict(path=name,classification='Exact complete union of reviewed leaf snapshots; only empty generated ancestors added. All valuable recovery material retained outside disposable boundary.',reviewed_leaf_targets=leaves))
 coverage.append(dict(path=name,leaves=len(leaves),entries=len(whole),logical_bytes=sum(r.get('bytes',0) for r in whole)))
req.update(targets=result,retained_proofs=[dict(path=p,sha256=sha) for p,sha in proofs.items()],collapsed_review=coverage,
 scope='Completed B/A2/supplement cold sources/restores, residual cold proof sets, historical GID0 private recovery tests and raw metadata, final evidence transfer/extraction, and proven earlier disposable cache/links. No managed original, source Git storage or active owner input.')
REQUEST.write_text(json.dumps(req,indent=2)+'\n')
print(json.dumps(dict(targets=len(result),proofs=len(proofs),logical_bytes=sum(x['logical_bytes'] for x in coverage))))
