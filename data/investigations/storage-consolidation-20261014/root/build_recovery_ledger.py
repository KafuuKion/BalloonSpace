#!/usr/bin/env python3
"""Refresh compact canonical conservation lookup from completed owner proofs.

Full member hashes remain in immutable source manifests. This index distinguishes
verified whole restoration from legacy evidence and native Git reconstruction.
"""
import datetime,json,hashlib
from pathlib import Path

BASE=Path(__file__).resolve().parents[4]
REPORT=BASE/'data/investigations/storage-consolidation-20261014'
def read(p):return json.loads(p.read_text())
def digest(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for block in iter(lambda:f.read(8*1024**2),b''):h.update(block)
 return h.hexdigest()
def rel(p):
 p=Path(p);return str(p.relative_to(BASE)) if p.is_absolute() and p.is_relative_to(BASE) else str(p)
def write(name,d):
 (REPORT/name).write_text(json.dumps(d,ensure_ascii=False,indent=2)+'\n')

entries=[];legacy=[]
for folder in sorted((BASE/'data/archives').iterdir()):
 if not folder.is_dir() or folder.is_symlink():continue
 vf=folder/'verification.json';sm=folder/'source-manifest.json'
 if not vf.is_file():continue
 v=read(vf)
 archive=v.get('archive')
 if archive:
  archive=Path(archive);archive=archive if archive.is_absolute() else BASE/archive
 else:
  carriers=[p for p in folder.glob('*.tar.xz') if p.is_file()]
  if len(carriers)!=1:continue
  archive=carriers[0]
 sha=v.get('archive_sha256',v.get('sha256'))
 whole=v.get('full_restore',v.get('actual_full_restore',False)) is True
 integrity=v.get('xz_integrity',False) is True
 members=v.get('member_hash_verification',v.get('full_archive_member_hash_verification',False)) is True
 if not archive.is_file() or not sha:continue
 sources=[]
 if sm.is_file():
  m=read(sm)
  for i in m.get('items',[]):sources.append(dict(old=rel(i['source']),member_root=i['member_root']))
  if m.get('schema')=='residual-cold-archive/v1':
   sources=[dict(old=p,member_root=p) for p in m['source_paths']]
  if v.get('schema')=='historical-signed-app-cold-preservation/v1':
   sources=[dict(old=x['bundle'],member_root='payload/'+x['bundle'],
                 relationship='complete_signed_app_snapshot',version=x['version'],
                 build=x['build'],revision=x['revision'],cdhash=x['cdhash']) for x in m['apps']]
 if v.get('source_gzip_sha256'):
  sources=[dict(old=x['from'],member_root='.',relationship='recompressed_tar_stream',
                original_carrier_sha256=v['source_gzip_sha256'],
                decompressed_tar_stream_sha256=v['decompressed_tar_stream_sha256'])
           for x in v['source_originals_moved_by_same_volume_rename']]
 row=dict(label=folder.name,archive=rel(archive),sha256=sha,archive_bytes=archive.stat().st_size,
  logical_bytes=v.get('logical_bytes'),member_count=v.get('member_count'),
  verified_integrity=integrity,verified_member_hashes=members,actual_full_restore=whole,
  recovery_entry=rel(folder/'README.md') if (folder/'README.md').is_file() else 'data/archives/README.md',
  verification=rel(vf),verification_sha256=digest(vf),sources=sources)
 if sm.is_file():row.update(source_manifest=rel(sm),source_manifest_sha256=digest(sm))
 (entries if whole and integrity and members else legacy).append(row)

# A native working directory is recovered by the tested standalone Git recipe,
# not by pretending its tracked history is a directory member in a tar file.
native=[]
plan=REPORT/'worktree-lifecycle/lifecycle-plan.json'
if plan.is_file():
 d=read(plan)
 # The owner canonical structure may evolve; original capture is immutable.
 for key in ('worktrees','rows','entries','mappings'):
  if isinstance(d.get(key),list):native=d[key];break
native_mapping=read(REPORT/'git/worktree-relocation-map.json')['mappings']
opaque=[]
gitai=BASE/'data/archives/gitai-current-preservation-20261014'
largest=REPORT/'worktree-lifecycle/gitai-preservation-74262/capture-proof.json'
largest_restore=REPORT/'worktree-lifecycle/gitai-preservation-74262/restored-working-log-restoration-proof.json'
if largest.is_file() and largest_restore.is_file():
 c,r=read(largest),read(largest_restore)
 if c.get('pass') is True and r.get('pass') is True and c['archive_sha256']==r['archive_sha256']:
  assert r.get('all_actual_restored_body_hashes_pathsets_mode_uidgid_birth_mtime_flags_acl_xattrs_equal') is True
  manifest=BASE/c['manifest'];m=read(manifest)
  assert digest(manifest)==c['manifest_sha256']
  opaque.append(dict(label='gitai-historical-largest-74262',archive=c['archive'],sha256=c['archive_sha256'],
   archive_bytes=c['archive_bytes'],logical_bytes=c['logical_bytes'],opaque_files=c['opaque_files'],
   source_manifest=c['manifest'],source_manifest_sha256=c['manifest_sha256'],
   capture_proof=rel(largest),capture_proof_sha256=digest(largest),
   actual_restoration_proof=rel(largest_restore),actual_restoration_proof_sha256=digest(largest_restore),
   actual_full_restore=True,full_member_hashes_and_metadata=True,
   recovery_entry=rel(gitai/'README.md'),manual_original_path_rehydrate_required=True,
   sources=[dict(old=rel(m['source']),member_root='payload')],
   offsite_backup='blocked by automatic review; local conservation only'))
for folder in sorted(gitai.glob('historical-remainder-*')):
 if not folder.is_dir() or folder.is_symlink():continue
 proof=folder/'preservation-proof.json';manifest=folder/'manifest.json'
 if not proof.is_file() or not manifest.is_file():continue
 p,m=read(proof),read(manifest)
 if p.get('pass') is not True:continue
 assert digest(manifest)==p['manifest_sha256'] and p['archive_sha256']==m['archive_sha256']
 actual=p['actual_restoration'];restoration=BASE/actual['proof']
 assert restoration.is_file() and digest(restoration)==actual['proof_sha256']
 restored=read(restoration)
 assert restored.get('pass') is True and restored.get('archive_sha256')==p['archive_sha256']
 opaque.append(dict(label='gitai-'+folder.name,archive=rel(folder/'values.tar.xz'),sha256=p['archive_sha256'],
  archive_bytes=p['archive_bytes'],logical_bytes=actual['logical_regular_bytes'],
  source_manifest=rel(manifest),source_manifest_sha256=p['manifest_sha256'],
  capture_proof=rel(folder/'capture-proof.json'),capture_proof_sha256=p['capture_proof_sha256'],
  preservation_proof=rel(proof),preservation_proof_sha256=digest(proof),
  actual_restoration_proof=rel(restoration),actual_restoration_proof_sha256=actual['proof_sha256'],
  actual_full_restore=True,full_member_hashes_and_metadata=True,
  recovery_entry=rel(gitai/'README.md'),manual_original_path_rehydrate_required=True,
  sources=[dict(old=x,member_root='payload/'+x) for x in m['core']['source_unit_paths']],
  offsite_backup='not uploaded; no offsite conservation claim'))
recovery=dict(schema=3,generated_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(),
 new_verified_cold_archives=entries,other_reviewed_verification_entries=legacy,
 opaque_gitai_recovery=opaque,
 native_git_recovery=dict(entry='data/archives/worktree-conservation-20261014/README.md',
  lifecycle='data/investigations/storage-consolidation-20261014/worktree-lifecycle/lifecycle-plan.json',
  evidence_archive='data/archives/worktree-conservation-20261014/final-evidence-and-recipes.tar.xz',
  evidence_sha256='a6a92e3160ea91aea59e5145a04b7626cd074f78c396c75786d8443bedd4e890',
  verified_drive_index='data/investigations/storage-consolidation-20261014/report/drive-backup/reassembly-manifest.json',
  original_relocation_mappings=native_mapping),
 archive_discovery='data/archives/README.md',
 notes_native_recovery=dict(entry='data/investigations/notes-core-native-20261014/README.md',
  drive_id='18zYBZ823LxqMn58Yji5DIJnTmYM8Ydhb',sha256='e720079d84e1f9abe22075ac4d4e870240ac413c5be67445c619481ee3ab4c72',archive_bytes=3889232,actual_full_restore=True),
 caveat='Whole-restore booleans apply only to linked exact proof scope. Historical toolchain rebuildability, external symlink target availability and product integration are separate facts. Disposable copies carry no recovery guarantee.')
# Completed topic-local preservation keeps its native composite recipe.
# Do not present reproducible SDK cache bytes as conserved historical values.
topics=[]
cache_meta=REPORT/'report/final-generated-cache-review/metadata.json'
if cache_meta.is_file():
 c=read(cache_meta);entry='data/investigations/storage-consolidation-20261014/report/final-generated-cache-review/'
 topics.append(dict(label='final-generated-project-cache-history',archive=entry+'cache-values.tar.xz',
  sha256=c['carrier_sha256'],archive_bytes=c['carrier_bytes'],logical_bytes=c['logical_regular_bytes'],
  source_manifest=rel(cache_meta),source_manifest_sha256=digest(cache_meta),
  recovery_entry=entry+'README.md',actual_full_restore=True,full_member_hashes_and_metadata=True,
  recovery_kind='opaque_generated_code_full_metadata',
  actual_restoration_proof=entry+'restoration-test-restoration-proof.json',
  sources=[dict(old=name,member_root='payload/'+name) for name in c['source_dirs']]))
donut=BASE/'data/investigations/donut-native-gpu-20261015'
donut_moves=REPORT/'report/donut-postrelease-storage/retirement.json'
if donut_moves.is_file():
 d=read(donut_moves);assert d['valuableDataSurvivesOutsideDeprecated']
 seals=read(donut/'preservation/POSTRELEASE-ARCHIVES.json')
 main='BalloonSpace-Donut-native-current-fixture-metal-v1-20261014.tar.xz'
 supplement='donut-postrelease-metadata-20261014.tar.xz'
 keep=[row for row in d['originalMoves'] if not '/preservation/' in row['oldPath']]
 topics.append(dict(label='donut-native-v1-composite-recovery',archive=rel(donut/'preservation'/main),
  sha256=seals[main]['sha256'],archive_bytes=seals[main]['bytes'],
  recovery_entry=rel(donut/'README.md'),recovery_kind='composite_donut_values_and_metadata',
  companion=rel(donut/'source/restore_postrelease.py'),companion_sha256=digest(donut/'source/restore_postrelease.py'),
  supplement=dict(archive=rel(donut/'preservation'/supplement),**seals[supplement]),
  actual_full_restore_valuable_scope=d['valuableRestorationPassed'],
  actual_restoration_proof=rel(REPORT/'report/donut-postrelease-storage/full-restoration.log'),
  valuable_bytes_scope='Original GPU/body inputs and postrelease metadata fully restored. Recorded Core/CPU compiler caches were retired as reproducible; exact original cache container bytes are not promised.',
  sources=[dict(old=row['oldPath'],member_root=donut.name+'/'+str(Path(row['oldPath']).relative_to(donut.relative_to(BASE))),
                relationship=('reproducible_cache_with_preserved_GPU_evidence_subset' if row['oldPath'].endswith('/build') else 'composite_verified_values')) for row in keep]))
recovery['verified_topic_recovery']=topics
loose=REPORT/'report/final-loose-bytecode-review'
if (loose/'verification.json').is_file():
 v=read(loose/'verification.json');m=read(loose/'source-manifest.json')
 assert v['actual_documented_cli_full_restore'] and v['full_member_hashes']
 topics.append(dict(label='historical-loose-endpoint-bytecode',archive=v['archive'],sha256=v['sha256'],
  archive_bytes=v['archive_bytes'],logical_bytes=v['logical_bytes'],actual_full_restore=True,
  recovery_entry=rel(loose/'README.md'),source_manifest=rel(loose/'source-manifest.json'),
  source_manifest_sha256=digest(loose/'source-manifest.json'),
  actual_restoration_proof=rel(loose/'verification.json'),
  sources=[dict(old=i['source'],member_root=i['member_root']) for i in m['items']]))
v2=donut/'v2';v2_moves=REPORT/'report/donut-postrelease-storage/v2-review/retirement.json'
if v2_moves.is_file():
 d=read(v2_moves);assert d['valuableDataSurvivesOutsideDeprecated']
 seals=read(v2/'preservation/POSTRELEASE-ARCHIVES.json')
 main='BalloonSpace-Donut-native-v2-operation-model-failure-20261014.tar.xz'
 supplement='donut-v2-postrelease-metadata-20261014.tar.xz'
 topics.append(dict(label='donut-native-v2-composite-recovery',archive=rel(v2/'preservation'/main),
  sha256=seals[main]['sha256'],archive_bytes=seals[main]['bytes'],recovery_entry=rel(v2/'README.md'),
  recovery_kind='composite_donut_values_and_metadata',topic_version='v2',
  companion=rel(v2/'source/restore_postrelease.py'),companion_sha256=digest(v2/'source/restore_postrelease.py'),
  supplement=dict(archive=rel(v2/'preservation'/supplement),**seals[supplement]),
  actual_full_restore_valuable_scope=d['valuableRestorationPassed'],
  actual_restoration_proof=rel(v2_moves.parent/'full-restoration.log'),
  valuable_bytes_scope='Exact operation executable/dSYM, inputs and failure evidence are restored. SDK module and primitive-block caches use pinned source/commands for regeneration; exact cache containers are not promised.',
  sources=[dict(old=row['oldPath'],member_root='v2/'+str(Path(row['oldPath']).relative_to(v2.relative_to(BASE))),
   relationship=('reproducible_cache_with_preserved_GPU_evidence_subset' if row['oldPath'].endswith('/build') else 'composite_verified_values'))
   for row in d['originalMoves'] if '/preservation/' not in row['oldPath']]))
write('archive-recovery-index.json',recovery)

old=read(REPORT/'migration-ledger.json');moves={}
for row in old['ordinary_moves']:moves[(row['old'],row['new'])]=row
def add(old,new,proof,label='',sha=None,**extra):
 if not old or not new:return
 old,new=rel(old),rel(new)
 row=dict(label=label or Path(proof).stem,old=old,new=new,state='verified-conservation',
  receipt=rel(proof),receipt_sha256=sha or digest(BASE/rel(proof)),**extra)
 p=BASE/new if not Path(new).is_absolute() else Path(new)
 row['destination_exists_now']=p.exists() or p.is_symlink()
 if new.startswith('__deprecated/') and not row['destination_exists_now']:row['current_disposition']='deleted disposable snapshot; recovery outside deprecated'
 moves[(old,new)]=row
for f in sorted((REPORT/'root').glob('*.json')):
 try:d=read(f)
 except (ValueError,OSError):continue
 if isinstance(d,dict) and d.get('state')=='verified' and d.get('old') and d.get('new'):
  add(d['old'],d['new'],f,d.get('label',''),files=d.get('files'),logical_bytes=d.get('logical_bytes'),leaf_sha256_inventory=True)
for folder in ('export-cache-lifecycle-20261014','export-cache-b-20261014','export-cache-a2-20261014','compiler-census-supplement-20261014'):
 for f in sorted((REPORT/'report/data-lifecycle'/folder).glob('*.json')):
  try:d=read(f)
  except (ValueError,OSError):continue
  if not isinstance(d,dict):continue
  if d.get('state') not in (None,'completed'):continue
  if not (d.get('archive') or 'disposition' in f.name):continue
  rows=[]
  for key in ('moves','source_moves','source_snapshot_moves'):
   if isinstance(d.get(key),list):rows+=d[key]
  for key in ('restore_copy_move','restore_copy_disposition'):
   if isinstance(d.get(key),dict):rows.append(d[key])
  for row in rows:
   oldpath=row.get('from',row.get('source',row.get('original')))
   if row.get('source_disposition'):
    add(oldpath,row['source_disposition'],f,archive=d.get('archive'),archive_sha256=d.get('archive_sha256'),leaf_sha256_inventory=True)
    add('actual-restoration:'+str(oldpath),row['restore_disposition'],f,classification='reproducible successful restoration test',archive=d.get('archive'),archive_sha256=d.get('archive_sha256'))
   else:add(oldpath,row.get('to',row.get('destination',row.get('deprecated'))),f,archive=d.get('archive'),archive_sha256=d.get('archive_sha256'),leaf_sha256_inventory=bool(d.get('archive')))
# Native topic dispositions preserve original per-file receipts and their exact hashes.
if donut_moves.is_file():
 d=read(donut_moves)
 for row in d['originalMoves']+d['restorationMoves']:
  add(row['oldPath'],row['newPath'],donut_moves,
      classification=row.get('classification','verified native topic preservation / reproducible source-bound cache'),
      full_body_metadata_move_proof=rel(REPORT/'report/donut-postrelease-storage/moved-files.json'))
if v2_moves.is_file():
 d=read(v2_moves)
 for row in d['originalMoves']+d['restorationMoves']:
  add(row['oldPath'],row['newPath'],v2_moves,
   classification=row.get('classification','verified native v2 topic preservation / reproducible source-bound cache'),
   full_body_metadata_move_proof=rel(v2_moves.parent/'moved-files.json'))
cache_move=REPORT/'report/final-generated-cache-review/relocation-proof.json'
if cache_move.is_file():
 d=read(cache_move);assert d['pass']
 for row in d['completed_moves']:
  add(row['source'],row['destination'],cache_move,classification='opaque old generated code fully conserved with actual macOS metadata restore')
for row in entries:
 v=read(BASE/row['verification'])
 for move in v.get('moves',[]):
  if isinstance(move,dict):add(move.get('from',move.get('source')),move.get('to',move.get('destination')),BASE/row['verification'],archive=row['archive'],archive_sha256=row['sha256'],leaf_sha256_inventory=True)
 if isinstance(v.get('source_originals_moved_by_same_volume_rename'),list):
  for move in v['source_originals_moved_by_same_volume_rename']:
   relationship=('recompressed TAR payload; original gzip carrier bytes intentionally not recreated'
                 if v.get('source_gzip_sha256') else 'complete signed historical app snapshot; no exact rebuild or release claim')
   add(move['from'],move['to'],BASE/row['verification'],archive=row['archive'],archive_sha256=row['sha256'],relationship=relationship)
for name in ('ordinary-source-relocation-proof.json','historical-source-relocation-proof.json'):
 f=REPORT/'worktree-lifecycle'/name
 d=read(f);assert d['pass']
 for row in d['worktrees']:
  add(row['source'],row['destination'],f,classification='native supported worktree relocation; unique body/history/metadata conserved',
      head=row['native_before']['head'],branch=row['native_before'].get('branch'),native_supported_move=True)

# Completed raw receipts remain fully available as hash-pinned cold members.
# Preserve their original path and byte hash without presenting a missing file
# as a live current reference or replacing that byte hash with a README hash.
receipt_repairs=[]
for row in moves.values():
 name=row.get('receipt_original_path',row.get('receipt'))
 if not isinstance(name,str):continue
 candidate=BASE/name if not Path(name).is_absolute() else Path(name)
 if candidate.is_file():continue
 if not name.startswith('data/') and (REPORT/name).is_file():continue
 absolute=candidate if candidate.is_absolute() else BASE/candidate
 if not name.startswith('data/') and name.startswith(('root/','git/')):absolute=REPORT/name
 hits=[]
 for archive in entries:
  for source in archive['sources']:
   oldpath=Path(source['old']);oldpath=oldpath if oldpath.is_absolute() else BASE/oldpath
   if absolute==oldpath:hits.append((archive,source))
 if not hits:continue
 archive,source=hits[-1]
 row['receipt_original_path']=name
 row['receipt']=dict(kind='verified-cold-member',archive=archive['archive'],member=source['member_root'],
  original_sha256=row.get('receipt_sha256'),archive_sha256=archive['sha256'],recovery_entry=archive['recovery_entry'])
 receipt_repairs.append(dict(old=name,current_archive=archive['archive'],member=source['member_root'],original_sha256=row.get('receipt_sha256')))
write('report/structure/current-receipt-reference-repairs.json',dict(schema=1,repairs=receipt_repairs))

write('migration-ledger.json',dict(schema=2,generated_utc=datetime.datetime.now(datetime.timezone.utc).isoformat(),
 ordinary_moves=list(moves.values()),git_worktree_mapping=old.get('git_worktree_mapping'),
 native_worktree_lifecycle='data/investigations/storage-consolidation-20261014/worktree-lifecycle/lifecycle-plan.json',
 historical_references=old.get('historical_references'),same_volume_moves_freed_bytes=0,
 cold_recovery_index='data/investigations/storage-consolidation-20261014/archive-recovery-index.json',
 active_workflow_restoration=(dict(receipt=rel(REPORT/'report/donut-active-continuation-restore-20261014/READY.json'),
  receipt_sha256=digest(REPORT/'report/donut-active-continuation-restore-20261014/READY.json'),
  current_inputs=read(REPORT/'report/donut-active-continuation-restore-20261014/READY.json')['moves'],
  note='Later parent instruction keeps overall Donut workflow active. Selected verified inputs/GPU values were restored into absent paths without overwriting current source; former retirement receipts remain historical.')
  if (REPORT/'report/donut-active-continuation-restore-20261014/READY.json').is_file() else None),
 accounting='Deletion receipts distinguish logical path bytes, hardlink/COW effects and concurrent global free-space observations. Moves alone free zero blocks.'))
print(json.dumps(dict(verified_cold_archives=len(entries),opaque_gitai_packages=len(opaque),other_entries=len(legacy),migration_rows=len(moves))))
