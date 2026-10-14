#!/usr/bin/env python3
"""Explicitly reconcile batch002's two completed renames, then finish two actions.

Existing receipts/journals remain byte-exact. No rollback, deletion, automatic
resume, expiry, GitAI command or Git ref/index operation is implemented.
"""
import ctypes,fcntl,gzip,hashlib,importlib.util,json,os,sys
from pathlib import Path
sys.dont_write_bytecode=True
ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches'
SCRIPT=OUT/'move_preserved_batches_v2.py'
PIN='63f1a94095f6a80f2d2c20b62c363af7fef7262bcfee77c14b1981af7c9d1f0b'
ADMIT=OUT/'historical-remainder-002-move-admission.json'
ADMIT_SHA='18906b6dfdc29f78d8a530d946d10c3e0373db9a3c7efcd19047321c2887c816'
if hashlib.sha256(SCRIPT.read_bytes()).hexdigest()!=PIN:raise SystemExit('Reviewed helper pin changed')
spec=importlib.util.spec_from_file_location('m',SCRIPT);m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
loaded=m.load_inputs(str(ADMIT),ADMIT_SHA)
a,raw,proofs,proof_bytes,packet,plan,batch,h,cap,apply,image,image_ids,carrier=loaded
runroot=OUT/'moves/historical-remainder-002'
oldjournal=m.control(runroot/'rename-journal.jsonl',16*1024**2)
oldrows=[json.loads(x) for x in oldjournal.splitlines()]
expected_moved=[{'source':u['path'],'destination':u['proposed_disposable_path']} for u in batch['units'][:2]]
m.need(oldrows[-1]['state']=='blocked' and oldrows[-1]['completed_moves']==expected_moved,'Exact two-rename interrupted state required')
beforebytes=m.control(runroot/'source-before.json.gz');before=json.loads(gzip.decompress(beforebytes))
imagebytes=m.control(runroot/'image-before.json.gz');imagebefore=json.loads(gzip.decompress(imagebytes))
protectedbytes=m.control(runroot/'protected-before.json.gz');protectedbefore=json.loads(gzip.decompress(protectedbytes))
def receipt(p,b):return {'file':p,'sha256':hashlib.sha256(b).hexdigest(),'bytes':len(b)}
rootfd=m.directory(ROOT);arcfd=m.directory(m.ARC);outfd=m.directory(runroot)
lease=os.open('historical-batches.capture-lease',m.FILE|os.O_RDWR,dir_fd=arcfd)
journal=None;events=hashlib.sha256();mutations=list(expected_moved)
def event(row):
 b=m.data({'utc':m.utc(),**row});v=memoryview(b)
 while v:
  n=os.write(journal,v);m.need(n>0,'Short reconciliation journal write');v=v[n:]
 os.fsync(journal);events.update(b)
try:
 fcntl.flock(lease,fcntl.LOCK_EX|fcntl.LOCK_NB);m.reserve(rootfd)
 journal=os.open('reconciliation-journal.jsonl',m.NEW,0o600,dir_fd=outfd)
 heads=h.native_heads(plan['summary']['current_heads']);contexts=h.protected_contexts(rootfd,heads,cap,apply)
 m.assert_protected_equal(protectedbefore,m.protected(rootfd,contexts,plan,h,cap,apply))
 after={}
 for z in expected_moved:
  m.need(m.exists(rootfd,z['source']) is None,'Reconciled original path unexpectedly exists')
  rows=m.snapshot(rootfd,z['destination'],h,cap,apply)
  m.equality(before[z['source']],rows,renamed_root=True);after[z['source']]=rows
  m.handles([ROOT/z['destination']])
 event({'state':'two_prior_renames_reconciled','old_journal_sha256':hashlib.sha256(oldjournal).hexdigest(),'all_body_full_mac_metadata_pathset_original_inodes_equal':True,'only_native_moved_root_ctime_and_read_atime_exceptions':True,'completed_moves':mutations})
 third=batch['units'][2];imagedest=m.IMAGES/batch['batch_id'];imagerel=str(image.relative_to(ROOT))
 actions=[{'source':third['path'],'destination':third['proposed_disposable_path'],'baseline':before[third['path']],'kind':'original_namespace'}, {'source':imagerel,'destination':str(imagedest.relative_to(ROOT)),'baseline':imagebefore,'kind':'actual_restoration_image'}]
 for z in actions:
  m.need(m.exists(rootfd,z['destination']) is None,'Remaining exact destination exists')
  rows=m.snapshot(rootfd,z['source'],h,cap,apply);m.equality(z['baseline'],rows)
  sf=m.directory((ROOT/z['source']).parent);df=m.directory((ROOT/z['destination']).parent)
  try:m.need(os.fstat(sf).st_dev==os.fstat(df).st_dev==rows['.']['metadata']['device'],'Same-volume requirement failed')
  finally:os.close(sf);os.close(df)
  m.handles([ROOT/z['source']])
 readyheads=h.native_heads(plan['summary']['current_heads'])
 m.need(readyheads['current_heads']==heads['current_heads'],'Native HEAD changed before remaining renames')
 ready=h.protected_contexts(rootfd,readyheads,cap,apply)
 m.need(ready['marker_ids']==contexts['marker_ids'] and ready['persistent_zero_byte_lock_controls']==contexts['persistent_zero_byte_lock_controls'] and ready['protected_log_paths']==contexts['protected_log_paths'],'Consumer/control state changed during reconciliation')
 m.assert_protected_equal(protectedbefore,m.protected(rootfd,ready,plan,h,cap,apply))
 lib=cap.LIB;lib.renameatx_np.argtypes=[ctypes.c_int,ctypes.c_char_p,ctypes.c_int,ctypes.c_char_p,ctypes.c_uint];lib.renameatx_np.restype=ctypes.c_int
 for ordinal,z in enumerate(actions,3):
  m.need(h.native_heads(plan['summary']['current_heads'])['current_heads']==heads['current_heads'],'Native HEAD changed before exact rename')
  rows=m.snapshot(rootfd,z['source'],h,cap,apply);m.equality(z['baseline'],rows);zero=m.handles([ROOT/z['source']])
  sf=m.directory((ROOT/z['source']).parent);df=m.directory((ROOT/z['destination']).parent)
  try:
   for parent,pinned in [((ROOT/z['source']).parent,sf),((ROOT/z['destination']).parent,df)]:
    current=m.directory(parent)
    try:m.need((os.fstat(current).st_dev,os.fstat(current).st_ino)==(os.fstat(pinned).st_dev,os.fstat(pinned).st_ino),'Literal rename parent changed from pinned no-follow FD')
    finally:os.close(current)
   m.need(m.exists(rootfd,z['destination']) is None and m.signature(os.stat(Path(z['source']).name,dir_fd=sf,follow_symlinks=False))==h.stat_signature_from_metadata(rows['.']['metadata']),'Fresh exclusive source/destination CAS failed')
   event({'state':'intent','ordinal':ordinal,'kind':z['kind'],'source':z['source'],'destination':z['destination'],'source_root_metadata':rows['.']['metadata'],'fresh_zero_handles':zero,'rename_API':'renameatx_np(RENAME_EXCL=4)'})
   rc=lib.renameatx_np(sf,os.fsencode(Path(z['source']).name),df,os.fsencode(Path(z['destination']).name),4)
   m.need(rc==0,'Exclusive same-volume rename failed');os.fsync(sf);os.fsync(df)
   mutations.append({'source':z['source'],'destination':z['destination']})
  finally:os.close(sf);os.close(df)
  moved=m.snapshot(rootfd,z['destination'],h,cap,apply);m.equality(rows,moved,renamed_root=True);after[z['source']]=moved
  m.need(m.exists(rootfd,z['source']) is None,'Original path exists after rename')
  event({'state':'completed','ordinal':ordinal,'kind':z['kind'],'source':z['source'],'destination':z['destination'],'same_inode_full_metadata_body_pathset_equal':True,'descendant_ctime_exact':True})
 finalheads=h.native_heads(plan['summary']['current_heads']);finalcontexts=h.protected_contexts(rootfd,finalheads,cap,apply)
 expectedmarkers=[z for z in contexts['marker_ids'] if not z['path'].startswith(third['path']+'/')]
 m.need(finalheads['current_heads']==heads['current_heads'] and finalcontexts['protected_log_paths']==contexts['protected_log_paths'] and finalcontexts['marker_ids']==expectedmarkers and finalcontexts['persistent_zero_byte_lock_controls']==contexts['persistent_zero_byte_lock_controls'],'Native/current/unmoved context changed')
 protectedafter=m.protected(rootfd,finalcontexts,plan,h,cap,apply);m.assert_protected_equal(protectedbefore,protectedafter)
 sa=m.guarded_receipt(outfd,'source-and-image-after.json.gz',after,True);sp=m.guarded_receipt(outfd,'protected-after.json.gz',protectedafter,True)
 zero=m.handles([ROOT/z['destination'] for z in mutations])
 for k,b in proof_bytes.items():m.need(m.control(Path(a['proofs'][k]['path']))==b,'Immutable admission input changed')
 m.archive_identity(packet,proofs['manifest'],h,cap,apply,carrier);m.reserve(rootfd)
 event({'state':'batch_complete','source_unit_count':3,'restoration_image_count':1,'attributed_bytes_freed':0})
 os.fchmod(journal,0o400);os.fsync(journal)
 result={'schema':m.SCHEMA,'pass':True,'utc':m.utc(),'batch_id':batch['batch_id'],'admission_sha256':ADMIT_SHA,'accepted_plan_sha256':m.PLAN_SHA,'immutable_input_proofs':a['proofs'],'all_six_preservation_proof_sha256':a['all_six_preservation_proof_sha256'],'source_unit_count':3,'original_type_counts':proofs['manifest']['core']['type_counts'],'original_logical_regular_bytes':batch['logical_bytes'],'source_before_receipt':receipt('source-before.json.gz',beforebytes),'image_before_receipt':receipt('image-before.json.gz',imagebytes),'source_and_image_after_receipt':sa,'protected_before_receipt':receipt('protected-before.json.gz',protectedbytes),'protected_after_receipt':sp,'rehydration_ledger':receipt('rehydration-ledger-entry.json',m.control(runroot/'rehydration-ledger-entry.json')),'heads_before':heads,'heads_after':finalheads,'consumer_contexts_before':contexts,'consumer_contexts_after':finalcontexts,'completed_moves':mutations,'destinations_after_zero_handles':zero,'all_original_source_and_actual_image_inodes_sha_bytes_full_mac_metadata_pathsets_preserved':True,'only_each_moved_root_ctime_has_native_rename_exception':True,'all_descendant_ctime_equal':True,'atime_only_read_volatile':True,'seven_original_current_contexts_and_managed_shared_controls_unchanged':True,'zero_byte_project_locks_unmoved_and_unchanged':True,'no_global_queued_state_claim':True,'no_GitAI_GC_delete_or_source_metadata_write':True,'attributed_bytes_freed':0,'root_owns_any_later_deprecated_deletion':True,'prior_interrupted_journal_sha256':hashlib.sha256(oldjournal).hexdigest(),'reconciliation_script_sha256':hashlib.sha256(Path(__file__).read_bytes()).hexdigest(),'reconciliation_journal_sha256':events.hexdigest(),'bounded_atime_only_observation_retries':m.ATIME_ONLY_OBSERVATION_RETRIES}
 m.guarded_receipt(outfd,'relocation-proof.json',result);print(json.dumps({'pass':True,'batch_id':batch['batch_id'],'source_units_moved':3,'prior_two_renames_reconciled':True,'image_moved':True}))
except BaseException as exc:
 if journal is not None:event({'state':'blocked','error_type':type(exc).__name__,'completed_moves':mutations,'owner_reconciliation_required':True})
 raise
finally:
 for fd in (journal,lease,outfd,arcfd,rootfd):
  if fd is not None:os.close(fd)
