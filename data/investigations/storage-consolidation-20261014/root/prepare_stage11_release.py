#!/usr/bin/env python3
"""Freeze remaining released non-Git source/restore batches, never delete."""
import hashlib,json,re,tarfile
from pathlib import Path
from migrate import digest,manifest

BASE=Path('~/Documents/Dev/BalloonSpace')
REPORT=BASE/'data/investigations/storage-consolidation-20261014'
OUT=REPORT/'root/release-reviewed-final-nongit-stage11-20261014.json'
assert not OUT.exists()
families={'export-cache-reviewed-20261014','residual-reviewed-20261014',
 'forensic-records-reviewed-20261014','forensic-stage10-reviewed-20261014',
 'curve-settings-reviewed-20261014','supplement-census-reviewed-20261014',
 'export-cache-a2-reviewed-20261014','export-cache-b-reviewed-20261014',
 'root-scratch-reviewed-20261014'}
proofs={};leaves={};cache={}
def rel(p):
 p=Path(p);return str(p.relative_to(BASE)) if p.is_absolute() else str(p)
def pin(p):
 p=BASE/rel(p);assert p.is_file() and not p.is_symlink() and not p.resolve().is_relative_to(BASE/'__deprecated')
 proofs[rel(p)]=digest(p)
def rows(p):
 if str(p) not in cache:cache[str(p)]=manifest(p)
 return cache[str(p)]

# Read only move headers first; large canonical-domain historical inventories
# are not relevant guard inputs for these exact disposable namespaces.
for f in sorted((REPORT/'root').glob('*.json')):
 with f.open() as stream:head=stream.read(4096)
 hit=re.search(r'"new"\s*:\s*("(?:[^"\\]|\\.)*")',head)
 if not hit:continue
 new=rel(json.loads(hit.group(1)));p=BASE/new
 if not new.startswith('__deprecated/') or Path(new).parts[1] not in families:continue
 if not (p.exists() or p.is_symlink()):continue
 d=json.loads(f.read_text())
 if d.get('state')!='verified':continue
 current=rows(p)
 if current!=d['after']:continue # deleted child or later parent expansion, reviewed separately
 pin(f);leaves[new]=dict(path=new,move_receipt=rel(f),move_receipt_sha256=digest(f),classification='Exact unchanged supported move of a proved cold source, actual successful restoration or generated metadata helper; recovery survives outside deprecated.')

# A released settings namespace contains its subsequently added extraction.
# Verify the complete union, permitting only generated ancestor directories and
# changed disposable directory mtimes. All original body/type/owner/mode fields
# and original inodes remain exact; original timestamps survive in the archive.
curve=BASE/'__deprecated/curve-settings-reviewed-20261014'
if curve.exists():
 expected={}
 for name in ('curve-settings-reviewed-20261014.json','curve-settings-restore-proof-reviewed-20261014.json'):
  f=REPORT/'root'/name;d=json.loads(f.read_text());prefix=Path(d['new']).relative_to(curve)
  prefix='' if str(prefix)=='.' else str(prefix)
  for r in d['after']:
   key=prefix+('/'+r['path'] if r['path']!='.' and prefix else r['path'] if r['path']!='.' else '')
   expected[key or '.']=r
  pin(f)
 whole=rows(curve)
 for r in whole:
  if r['path'] not in expected:assert r['type']=='dir';continue
  old=expected[r['path']]
  for k,v in old.items():
   if k=='path' or (k=='mtime_ns' and r['type']=='dir'):continue
   assert r.get(k)==v,(r['path'],k)
 assert all(x in {r['path'] for r in whole} for x in expected)
 leaves[rel(curve)]=dict(path=rel(curve),classification='Full union of archived opaque settings and proved real extraction; only generated ancestor directories added. Source provenance remains explicitly unknown.')

# The old full restore left one generated xattr JSON sidecar. Its complete body
# must match the immutable tar metadata member before it can be disposed.
side=BASE/'__deprecated/export-cache-reviewed-20261014/restore-proofs/selected-dry-lifecycle-identity-build-20261014/__CONSOLIDATION_XATTRS__.json'
if side.exists():
 folder=BASE/'data/archives/selected-dry-lifecycle-identity-build-20261014'
 arc=folder/'selected-dry-lifecycle-identity-build-20261014.tar.xz'
 with tarfile.open(arc,'r:xz') as tar:
  member=tar.getmember('__CONSOLIDATION_XATTRS__.json');body=tar.extractfile(member).read()
 assert hashlib.sha256(body).hexdigest()==digest(side) and len(body)==side.stat().st_size
 leaves[rel(side)]=dict(path=rel(side),classification='Exact generated xattr metadata member duplicate; canonical tar metadata and source manifest retained.')
 for p in folder.iterdir():
  if p.is_file():pin(p)

# Pin conservation controls and exact immutable carriers for all released
# families; mutable GitAI packages and another owner scratch are excluded.
labels={'consolidation-forensic-records-20261014','consolidation-stage10-action-records-20261014',
 'compiler-census-supplement-b-20261014','compiler-census-a2-residual-mixed-20261014',
 'curve-native-settings-residue-20261014','svg-chain-build-roots-20261014','connected496-cold-cache-xz9-20261014'}
for label in sorted(labels):
 folder=BASE/'data/archives'/label;v=json.loads((folder/'verification.json').read_text())
 assert v.get('full_restore',v.get('actual_full_restore')) and v['xz_integrity']
 for p in folder.iterdir():
  if p.is_file():pin(p)
for sub in ('report/forensic-compaction-execution','report/forensic-stage10-execution',
 'report/data-lifecycle/compiler-census-supplement-20261014','report/curve-settings-retirement','report/residual-storage-audit'):
 for p in (REPORT/sub).glob('*.json'):pin(p)

# Residual owner uses a dedicated whole batch receipt rather than root move
# receipts. Full payload proof plus exact source gzip body identifies conversion.
for label in ('svg-chain-build-roots-20261014','connected496-cold-cache-xz9-20261014'):
 folder=BASE/'data/archives'/label;v=json.loads((folder/'verification.json').read_text())
 name=v['rootdep_batch'];p=BASE/name
 if not p.exists():continue
 assert v['full_archive_member_hash_verification'] and v['actual_full_restore'] and v['source_CAS_before_and_after']
 assert digest(BASE/v['archive'])==v['archive_sha256']
 if v.get('source_gzip_sha256'):
  moved=v['source_originals_moved_by_same_volume_rename'];assert len(moved)==1
  assert digest(BASE/moved[0]['to'])==v['source_gzip_sha256']
  sm=json.loads((folder/'source-manifest.json').read_text());actual={r['path']:r for r in rows(BASE/v['restore_root'])}
  for r in sm['new_member_records']:
   got=actual[r['name']]
   for k in ('type','mode','uid','gid','target','sha256'):
    if k in r:
     value='link' if k=='type' and r[k]=='symlink' else r[k]
     assert got.get(k)==value,(r['name'],k)
   if r['type']=='symlink':assert got['target']==r['linkname']
   if r['type']=='file':assert got['bytes']==r['size']
 else:
  sm=json.loads((folder/'source-manifest.json').read_text())
  wanted={r['path']:r for r in sm['members']}
  for kind in ('source-originals','restore'):
   actual={r['path']:r for r in rows(p/kind)}
   for name2,r in wanted.items():
    got=actual[name2]
    for k in ('type','mode','uid','gid','target','bytes','sha256'):
     if k in r:assert got.get(k)==r[k]
 leaves[name]=dict(path=name,classification='Completed exact residual full archive/member/real restoration/source-CAS proof. Recompressed gzip conserves the complete TAR payload; original carrier byte identity is intentionally not recoverable from XZ.')

for p in (REPORT/'report/root-scratch-retirement').glob('*.json'):pin(p)

groups={}
for name,t in leaves.items():groups.setdefault('/'.join(Path(name).parts[:2]),[]).append(t)
targets=[];coverage=[]
for family in sorted(families):
 root=BASE/'__deprecated'/family
 if not root.exists():continue
 name=rel(root);selected=groups.get(name,[]);known={}
 for t in selected:
  prefix=str((BASE/t['path']).relative_to(root));prefix='' if prefix=='.' else prefix
  for r in rows(BASE/t['path']):
   key=prefix+('/'+r['path'] if r['path']!='.' and prefix else r['path'] if r['path']!='.' else '')
   key=key or '.';normalized=dict(r,path=key)
   assert key not in known or known[key]==normalized,(name,key)
   known[key]=normalized
 whole=rows(root)
 for r in whole:
  if r['path'] in known:assert all(r.get(k)==v for k,v in known[r['path']].items() if k!='path')
  else:assert r['type']=='dir','Unreviewed payload '+name+'/'+r['path']
 targets.append(dict(path=name,classification='Complete reviewed union; every payload is conserved or an exact successful extraction/helper duplicate. Empty generated ancestors carry no independent value.',reviewed_leaf_targets=selected))
 coverage.append(dict(path=name,leaves=len(selected),entries=len(whole),logical_bytes=sum(r.get('bytes',0) for r in whole)))
auth=REPORT/'root/user-release-space-approval-20261014.json'
request=dict(schema=1,root_review_complete=True,authorization_sha256=digest(auth),targets=targets,
 retained_proofs=[dict(path=p,sha256=sha) for p,sha in proofs.items()],collapsed_review=coverage,
 scope='Exact completed residual/supplement/source-settings/forensic originals and actual restore copies plus empty released namespaces. GitAI, managed originals, main Git, and active Root scratch excluded.')
OUT.write_text(json.dumps(request,indent=2)+'\n')
print(json.dumps(dict(request=rel(OUT),targets=len(targets),proofs=len(proofs),logical_bytes=sum(x['logical_bytes'] for x in coverage))))
