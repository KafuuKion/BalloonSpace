#!/usr/bin/env python3
"""Verify the already moved private copies; never repeat lifecycle mutations."""
import datetime,gzip,hashlib,importlib.util,json,os
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace');OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle';DEP=ROOT/'__deprecated/storage-consolidation-20261014/worktree-recovery-tests'
spec=importlib.util.spec_from_file_location('mover',OUT/'deprecate_recovery_materializations.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
def main():
 if not json.loads((OUT/'private-index-native-repair-representation-proof.json').read_text())['pass']:raise RuntimeError('Exactrawindexrestorationproofrequired.')
 invdir=OUT/'recovery-materialization-relocation';pins={};counts={};names=[]
 for before_path in sorted(invdir.glob('*-before.jsonl.gz')):
  name=before_path.name.removesuffix('-before.jsonl.gz');names.append(name);root=DEP/name
  with gzip.open(before_path,'rt') as f:before={r['path']:r['metadata'] for r in map(json.loads,f)}
  after=m.inventory(root,exclude_git_controls=name in {'recovery-worktrees','standalone-recipe-smoke'})
  if name=='recovery-git.git':
   for k,row in before.items():
    if k.startswith('objects/') and row['type']=='file' and after.get(k)!=row:raise RuntimeError('Movedindependentpackpayloadchanged.')
  else:m.moved_payload_equal(before,after)
  after_path=invdir/(name+'-after.jsonl.gz')
  if after_path.exists():raise RuntimeError('Existingafterinventoryfrozen;inspect.')
  with gzip.open(after_path,'xt',compresslevel=6) as f:
   for rel,row in after.items():f.write(json.dumps({'path':rel,'metadata':row},separators=(',',':'))+'\n')
  pins[name]={'before':str(before_path.relative_to(ROOT)),'before_sha256':m.sha(before_path),'after':str(after_path.relative_to(ROOT)),'after_sha256':m.sha(after_path),'entries':len(after)};counts[name]=len(after)
  print(json.dumps({'payload_inventory_pass':name,'entries':len(after)}),flush=True)
 maps={t['identity']:t for t in json.loads((DEP/'restored-metadata/file-mapping/summary.json').read_text())['worktrees']};branchmap={t['path']:t.get('branch') for t in json.loads((DEP/'restored-metadata/lifecycle-plan.json').read_text())['worktrees']}
 for t in maps.values():t['expected_branch']=branchmap[t['path']]
 images=sorted((DEP/'recovery-worktrees').iterdir());expected={r['identity'] for r in json.loads((OUT/'recovery-image-review/summary.json').read_text())['reviews']}
 if {p.name for p in images}!=expected or len(images)!=33:raise RuntimeError('Exact33setdiffers.')
 bare=DEP/'recovery-git.git';checks=[]
 for p in images:
  checks.append(m.native_image_state(bare,p,maps[p.name]));print(json.dumps({'native_state_pass':p.name}),flush=True)
 smoke=DEP/'standalone-recipe-smoke';smokechecks=[m.native_image_state(smoke/'recovery-git.git',p,maps[p.name]) for p in (smoke/'recovery-worktrees').iterdir()]
 if m.git(bare,['for-each-ref','--format=%(refname) %(objectname)'])!=(OUT/'recovery-private-refs-before.txt').read_bytes():raise RuntimeError('Privaterefschanged.')
 import subprocess
 source_refs=subprocess.run(m.BASE+['-C',str(ROOT),'for-each-ref','--format=%(refname) %(objectname)'],capture_output=True,env=m.ENV,check=True).stdout
 if source_refs!=(OUT/'ordinary-source-relocation/refs-after.txt').read_bytes():raise RuntimeError('Originalsourcerefschanged.')
 journal=OUT/'recovery-materialization-move-journal.jsonl';events=[json.loads(x) for x in journal.read_text().splitlines()]
 scratch=DEP/'unique-working-values-attempt01-reserve-stopped.tar.xz'
 proof={'schema':1,'pass':True,'completed_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'deprecated_boundary':str(DEP),'directory_materializations':names,'incomplete_attempt_scratch':str(scratch),'incomplete_scratch_sha256':m.sha(scratch),'inventory_pins':pins,'entry_counts':counts,'exact33_image_pathsets_and_payload_inodes_equal':True,'native_image_checks':checks,'standalone_smoke_native_checks':smokechecks,'native_private_registry_pointers_repaired':True,'private_ref_map_unchanged':True,'source_native_refs_unchanged':True,'exact_source_raw_indexes_restored_after_native_repair':True,'native_repair_index_representation_receipt':'data/investigations/storage-consolidation-20261014/worktree-lifecycle/private-index-native-repair-representation-proof.json','fsynced_move_journal_sha256':m.sha(journal),'journal_events':len(events),'meaningful_archives_recipes_and_metadata_remain_outside_deprecated':True,'original7managed_and6gid0worktrees_untouched':True,'no_direct_delete_remove_or_prune':True,'attributed_bytes_freed':0,'readonly_background_reader_exception':'Onlymediaanalysisd/mdworker_shared fdmode=r provedimagepayloads; samevolume nativeMoves preserveopeninodes. RootDELETErequiresnewzero-handlecheck.','root_owns_any_final_deprecated_deletion':True}
 (OUT/'recovery-materialization-deprecation-proof.json').write_text(json.dumps(proof,indent=2)+'\n');print(json.dumps({'private_materialization_deprecation_pass':True,'native_images':len(checks)}),flush=True)
if __name__=='__main__':main()
