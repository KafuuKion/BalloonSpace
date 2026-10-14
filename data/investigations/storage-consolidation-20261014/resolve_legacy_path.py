#!/usr/bin/env python3
"""Read-only lookup for frozen historical paths; never restores over live files."""
import argparse,json
from pathlib import Path
HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[2]
def absolute(p):
 p=Path(p);return p if p.is_absolute() else ROOT/p
def within(p,base):
 try:return p.relative_to(base)
 except ValueError:return None
def resolve(raw):
 p=absolute(raw)
 # Valuable cold originals resolve to a verified archive, never to disposable copies.
 recovery=json.loads((HERE/'archive-recovery-index.json').read_text())
 def cold(path):
  hits=[]
  for a in recovery['new_verified_cold_archives']+recovery.get('opaque_gitai_recovery',[])+recovery.get('verified_topic_recovery',[]):
   for s in a['sources']:
    source=absolute(s['old']);suffix=within(path,source)
    if suffix is not None:hits.append((len(source.parts),a,s,suffix))
  if not hits:return None
  _,a,s,suffix=max(hits,key=lambda x:x[0])
  result={'kind':'verified_cold_archive','archive':str(absolute(a['archive'])),'member':str(Path(s['member_root'])/suffix),'sha256':a['sha256'],'recovery_entry':str(absolute(a['recovery_entry']))}
  if a.get('recovery_kind')=='composite_donut_values_and_metadata':
   result.update(kind='verified_composite_topic_recovery',companion=str(absolute(a['companion'])),
                 supplement=a['supplement'],relative_topic_payload=str(suffix),
                 current_path=str(path),current_value_present=path.exists(),
                 instruction='Use the pinned standalone composite recipe in a NEW directory: main packet, nested original input, then exact metadata/GPU supplement. Never extract over the current topic; this preserves its exact bounded version evidence, not product integration.')
   if s.get('relationship')=='reproducible_cache_with_preserved_GPU_evidence_subset':
    result.update(kind='reproducible_cache_and_preserved_GPU_evidence',
                  instruction='Only the valuable executable/dSYM/evidence subset is bitwise conserved. SDK/compiler and explicitly reproducible inputs use retained source/toolchain/commands for regeneration; original cache container bytes are not promised. Run composite restoration into a NEW location and do not overwrite the current topic.')
  if a.get('manual_original_path_rehydrate_required'):
   result.update(kind='opaque_gitai_manual_restore',source_namespace=s['old'],
                 instruction='Restore the complete namespace with the exact pinned GitAI recipe into a NEW directory, verify all opaque bytes and macOS metadata, then rehydrate its exact original path before historical checkout/worktree/reset consumption. Never overwrite an existing namespace or treat the archive as automatic GitAI discovery.')
  if s.get('relationship')=='recompressed_tar_stream':
   result.update(kind='verified_recompressed_tar_payload',original_carrier_sha256=s['original_carrier_sha256'],
                 decompressed_tar_stream_sha256=s['decompressed_tar_stream_sha256'],
                 instruction='Restore the complete conserved TAR payload from XZ; original gzip container bytes intentionally differ and are not promised as recoverable.')
  return result
 if result:=cold(p):return result
 lifecycle=json.loads((HERE/'worktree-lifecycle/lifecycle-plan.json').read_text())
 def native(path):
  for row in lifecycle['worktrees']:
   if row.get('main'):continue
   suffix=within(path,absolute(row['path']))
   if suffix is None or not row.get('recovery_verified'):continue
   return {'kind':'conserved_registered_worktree','historical_path':str(path),
           'relative_payload':str(suffix),'head':row['head'],'branch':row.get('branch'),
           'lifecycle':row['lifecycle'],'recovery_entry':str(ROOT/'data/archives/worktree-conservation-20261014/README.md'),
           'instruction':'Use the verified standalone native Git reconstruction recipe in a NEW location; dirty/untracked values and macOS metadata are separate preserved inputs. Never recreate or overwrite the live checkout implicitly.'}
 if result:=native(p):return result
 for row in json.loads((HERE/'root/duplicate-export-verification.json').read_text()):
  suffix=within(p,Path(row['duplicate']))
  if suffix is not None:return {'kind':'retained_duplicate','path':str(Path(row['retained'])/suffix),'sha256':row['sha256']}
 rows=json.loads((HERE/'migration-ledger.json').read_text())['ordinary_moves']
 git=json.loads((HERE/'git/worktree-relocation-map.json').read_text())['mappings']
 maps=[(absolute(r['old']),absolute(r['new'])) for r in rows]+[(absolute(r['source']),absolute(r['destination'])) for r in git]
 seen=set()
 for _ in range(64):
  if str(p) in seen:raise ValueError('mapping cycle')
  seen.add(str(p));hits=[(len(src.parts),src,dst,within(p,src)) for src,dst in maps if within(p,src) is not None]
  if not hits:break
  _,src,dst,suffix=max(hits,key=lambda x:x[0]);p=dst/suffix
  if result:=cold(p):return result
  if result:=native(p):return result
 if within(p,ROOT/'__deprecated') is not None:
  return {'kind':'disposable_or_rebuildable','path_at_migration':str(p),'exists_now':p.exists(),'instruction':'No rollback guarantee. Use cache provenance/rebuild recipe or retained canonical duplicate; do not depend on this path.'}
 return {'kind':'current_path','path':str(p),'exists':p.exists()}
if __name__=='__main__':
 ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('old_path');a=ap.parse_args();print(json.dumps(resolve(a.old_path),ensure_ascii=False,indent=2))
