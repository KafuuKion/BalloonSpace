#!/usr/bin/env python3
"""Review exact independently conserved GitAI/forensic sources for release.

No live .git directory is a deletion target. Future history use requires manual
rehydration; local conservation is separate from the blocked Drive transfer.
"""
import json
from pathlib import Path
from migrate import digest,manifest
BASE=Path('~/Documents/Dev/BalloonSpace')
REPORT=BASE/'data/investigations/storage-consolidation-20261014'
OUT=REPORT/'root/release-conserved-gitai-forensic-stage12-20261014.json'
assert not OUT.exists()
proofs={};targets=[]
def rel(p):
 p=Path(p);return str(p.relative_to(BASE)) if p.is_absolute() else str(p)
def pin(p):
 p=BASE/rel(p);assert p.is_file() and not p.is_symlink() and not p.resolve().is_relative_to(BASE/'__deprecated')
 proofs[rel(p)]=digest(p)
def checked(name):
 d=json.loads((REPORT/name).read_text());assert d.get('pass') is True
 pin(REPORT/name);return d

loc=checked('worktree-lifecycle/gitai-preservation-74262/relocation-proof.json')
ind=checked('worktree-lifecycle/gitai-preservation-74262/independent-review/namespace-postmove-review.json')
assert ind['review']=='PASS' and ind['relocation_proof_sha256']==digest(REPORT/'worktree-lifecycle/gitai-preservation-74262/relocation-proof.json')
folder=BASE/'data/archives/gitai-current-preservation-20261014'
arc=folder/'working-log-74262c55adc76cdf6784121e9a0f834c40e51fee.tar.xz'
sm=folder/'working-log-74262c55adc76cdf6784121e9a0f834c40e51fee-manifest.json'
assert digest(arc)==loc['archive_sha256'] and digest(sm)==loc['manifest_sha256']
m=json.loads(sm.read_text());expected=m['source_original_metadata']
for key in ('destination','restore_image_destination'):
 p=Path(loc[key]);assert p.is_relative_to(BASE/'__deprecated')
 current={r['path']:r for r in manifest(p)};assert current.keys()==expected.keys()
 for name,row in expected.items():
  got=current[name];meta=row['metadata'];typ={'regular_file':'file','directory':'dir','symlink':'link'}[meta['type']]
  for field,value in dict(type=typ,mode=meta['mode'],uid=meta['uid'],gid=meta['gid'],mtime_ns=meta['mtime_ns']).items():
   assert got[field]==value,(name,field)
  if typ=='file':assert got['bytes']==row['bytes'] and got['sha256']==row['sha256']
  if key=='destination':assert got['inode']==meta['inode'] and got['dev']==meta['device']
 targets.append(dict(path=rel(p),classification='Opaque historical GitAI value conserved by xz-9, full real restoration and independent postmove body/full macOS metadata proof; manual original-path rehydrate gate retained. Both original and actual test image disposable; no offsite copy claimed.'))
for p in (arc,sm,folder/'preserve_and_restore.py'):pin(p)
for p in (folder/'recovery-recipes').iterdir():
 if p.is_file():pin(p)

proof=checked('worktree-lifecycle/forensic-evidence-retirement/proof.json')
review=checked('worktree-lifecycle/gitai-preservation-74262/independent-review/forensic-evidence-postmove-review.json')
assert review['review']=='PASS'
plan=REPORT/'worktree-lifecycle/forensic-evidence-retirement/plan.json';pin(plan)
rows=json.loads(plan.read_text())['exact_files'];p=Path(proof['destination']);actual=manifest(p)
wanted={r['source_path']:r for r in rows};files={r['path']:r for r in actual if r['type']=='file'}
assert files.keys()==wanted.keys()
for name,row in wanted.items():assert files[name]['bytes']==row['bytes'] and files[name]['sha256']==row['sha256']
assert len(files)==496 and sum(r['bytes'] for r in files.values())==341982307
targets.append(dict(path=rel(p),classification='496 exact packet-member duplicates with full source inode/metadata/body CAS and independent postmove proof; 107 current entry/recipe/concise receipts remain outside deprecated.'))
for n in ('final-evidence-and-recipes.tar.xz','final-evidence-and-recipes-members.json'):
 pin(BASE/'data/archives/worktree-conservation-20261014'/n)
pin(REPORT/'worktree-lifecycle/final-evidence-restoration-proof.json')

# The last 85 large ordinary move inventories are conserved whole; source and
# restore maps prove every raw receipt still available from one immutable carrier.
folder=BASE/'data/archives/consolidation-migration-records-20261014';v=json.loads((folder/'verification.json').read_text())
assert v['xz_integrity'] and v['member_hash_verification'] and v['full_restore']
source=json.loads((folder/'source-manifest.json').read_text())['items']
p=BASE/'__deprecated/forensic-migration-records-reviewed-20261014'
actual=manifest(p);wanted={}
for item in source:
 assert len(item['manifest'])==1 and item['manifest'][0]['type']=='file'
 wanted[item['member_root']]=item['manifest'][0]
disposition=json.loads((REPORT/'report/forensic-migration-records-execution/disposition.json').read_text())
source_locations={x['original']:str((BASE/x['preserved_as']).relative_to(p/'source')) for x in disposition['source_originals_moved']}
assert len(source_locations)==85
for kind in ('source','restore'):
 current={r['path']:r for r in manifest(p/kind)}
 normalized={source_locations[name] if kind=='source' else name:row for name,row in wanted.items()}
 for name,row in normalized.items():
  got=current[name]
  for field in ('type','mode','uid','gid','bytes','sha256','mtime_ns'):assert got[field]==row[field]
 for name,row in current.items():
  if name not in normalized:assert row['type']=='dir' or name=='__CONSOLIDATION_XATTRS__.json'
targets.append(dict(path=rel(p),classification='85 completed immutable historical raw move inventories, 709760734B, conserved whole and actually restored; canonical current ledger contains cold-member receipt locators.'))
for p in folder.iterdir():
 if p.is_file():pin(p)
for p in (REPORT/'report/forensic-migration-records-execution').glob('*.json'):pin(p)

f=REPORT/'root/retire-blocked-gitai-upload-staging-20261014.json';d=json.loads(f.read_text())
p=Path(d['new']);assert manifest(p)==d['after'] and d['state']=='verified'
pin(f);pin(REPORT/'report/drive-backup/gitai-blocked-staging-retirement-proof.json');pin(REPORT/'report/drive-backup/gitai-upload-blocker-20261014.json')
targets.append(dict(path=rel(p),move_receipt=rel(f),move_receipt_sha256=digest(f),classification='Only the exact reproducible first100663296-byte source range of the retained GitAI carrier; upload and identical retry both rejected before execution, no offsite backup or unique staging value.'))
auth=REPORT/'root/user-release-space-approval-20261014.json'
request=dict(schema=1,root_review_complete=True,authorization_sha256=digest(auth),targets=targets,
 retained_proofs=[dict(path=p,sha256=sha) for p,sha in proofs.items()],
 scope='Exact largest historical GitAI cold source/repro image, packet-matched forensic controls, 85 raw migration receipts/source+restore, and rejected-upload derived staging. No .git path, main pack, protected namespace or managed working directory.')
OUT.write_text(json.dumps(request,indent=2)+'\n')
print(json.dumps(dict(request=rel(OUT),targets=len(targets),proofs=len(proofs))))
