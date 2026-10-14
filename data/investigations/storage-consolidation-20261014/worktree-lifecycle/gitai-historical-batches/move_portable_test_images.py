#!/usr/bin/env python3
"""Retire three fully proven, archive-reproducible private test images only."""
import ctypes,gzip,hashlib,importlib.util,json,os,sys
from pathlib import Path
sys.dont_write_bytecode=True
ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches'
SCRIPT=OUT/'move_preserved_batches_v2.py'
if hashlib.sha256(SCRIPT.read_bytes()).hexdigest()!='63f1a94095f6a80f2d2c20b62c363af7fef7262bcfee77c14b1981af7c9d1f0b':raise SystemExit('Reviewed helper changed')
spec=importlib.util.spec_from_file_location('m',SCRIPT);m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
loaded=m.load_inputs(str(OUT/'historical-remainder-001-move-admission.json'),'e2b273652ff0c5cfd80a365eb36a5db03a2c1bbfe39f61c4914270b13f0c86a1')
a,_,proofs,_,packet,_,_,h,cap,apply,_,_,carrier=loaded
core=proofs['manifest']['core'];extra=['.',*core['scaffold_directories']]
run=OUT/'portable-test-retirement-v3';run.mkdir(mode=0o700)
rootfd=m.directory(ROOT);outfd=m.directory(run);journal=os.open('journal.jsonl',m.NEW,0o600,dir_fd=outfd)
pins={};before={};after={};actions=[]
def event(r):
 b=m.data({'utc':m.utc(),**r});v=memoryview(b)
 while v:
  n=os.write(journal,v);m.need(n>0,'Short auxiliary journal write');v=v[n:]
 os.fsync(journal)
try:
 m.reserve(rootfd)
 for label in ['portable-restorer-001','portable-restorer-001-v2','portable-restorer-001-v3']:
  src=OUT/'restore-tests.noindex'/label;dest=ROOT/'__deprecated/storage-consolidation-20261014/gitai-portable-restore-tests'/label
  op=src.parent/(label+'-restoration-proof.json');ip=OUT/'independent-review'/(label+'-independent-review.json')
  ob=m.control(op);ib=m.control(ip);owner=json.loads(ob);review=json.loads(ib)
  m.need(owner['pass'] is True and review['pass'] is True and review['owner_restoration_proof_sha256']==m.sha(ob) and review['archive_sha256']==proofs['manifest']['archive_sha256'] and review['manifest_sha256']==a['proofs']['manifest']['sha256'] and review['regular_files']==1318 and review['logical_regular_bytes_hashed']==387073691 and review['actual_paths']==1408,'Full exact auxiliary restoration/independent PASS required')
  for k in ['body_hash_or_stability_failures','metadata_mismatch_entries','private_inode_or_nlink_failures','immediate_timestamp_failures','pathset_failures']:m.need(review[k]==[],'Auxiliary unresolved failure')
  ids={r['path']:(r['restored_device'],r['restored_inode'],r['restored_nlink']) for r in owner['per_entry_checks']}
  rel=str(src.relative_to(ROOT));rows=m.snapshot(rootfd,rel,h,cap,apply,expected=core['source_entries'],image_identity=ids,extra_dirs=extra)
  df=m.mkdirs(rootfd,str(dest.parent.relative_to(ROOT)));os.close(df)
  m.need(m.exists(rootfd,str(dest.relative_to(ROOT))) is None,'Auxiliary target exists')
  m.handles([src]);before[label]=rows
  pins[label]={'owner_proof':str(op.relative_to(ROOT)),'owner_proof_sha256':m.sha(ob),'independent_proof':str(ip.relative_to(ROOT)),'independent_proof_sha256':m.sha(ib)}
  actions.append((label,src,dest))
 m.guarded_receipt(outfd,'before.json.gz',before,True);m.guarded_receipt(outfd,'proof-pins.json',pins)
 lib=cap.LIB;lib.renameatx_np.argtypes=[ctypes.c_int,ctypes.c_char_p,ctypes.c_int,ctypes.c_char_p,ctypes.c_uint];lib.renameatx_np.restype=ctypes.c_int
 for label,src,dest in actions:
  rows=m.snapshot(rootfd,str(src.relative_to(ROOT)),h,cap,apply);m.equality(before[label],rows);zero=m.handles([src])
  sf=m.directory(src.parent);df=m.directory(dest.parent)
  try:
   m.need(os.fstat(sf).st_dev==os.fstat(df).st_dev==rows['.']['metadata']['device'],'Auxiliary cross-volume move')
   for parent,fd in [(src.parent,sf),(dest.parent,df)]:
    cur=m.directory(parent)
    try:m.need((os.fstat(cur).st_dev,os.fstat(cur).st_ino)==(os.fstat(fd).st_dev,os.fstat(fd).st_ino),'Literal parent changed')
    finally:os.close(cur)
   m.need(m.exists(rootfd,str(dest.relative_to(ROOT))) is None and m.signature(os.stat(src.name,dir_fd=sf,follow_symlinks=False))==h.stat_signature_from_metadata(rows['.']['metadata']),'Auxiliary immediate CAS failed')
   event({'state':'intent','label':label,'source':str(src.relative_to(ROOT)),'destination':str(dest.relative_to(ROOT)),'fresh_zero_handles':zero})
   m.need(lib.renameatx_np(sf,os.fsencode(src.name),df,os.fsencode(dest.name),4)==0,'Exclusive auxiliary rename failed');os.fsync(sf);os.fsync(df)
  finally:os.close(sf);os.close(df)
  moved=m.snapshot(rootfd,str(dest.relative_to(ROOT)),h,cap,apply);m.equality(rows,moved,renamed_root=True);after[label]=moved
  m.need(m.exists(rootfd,str(src.relative_to(ROOT))) is None,'Auxiliary old path remains')
  event({'state':'completed','label':label,'same_inode_full_body_metadata_pathset_equal':True,'only_root_native_rename_ctime_exception':True})
 m.guarded_receipt(outfd,'after.json.gz',after,True)
 m.archive_identity(packet,proofs['manifest'],h,cap,apply,carrier)
 for label,src,dest in actions:
  m.handles([dest])
  for key in ('owner','independent'):
   row=pins[label];m.need(m.sha(m.control(ROOT/row[key+'_proof']))==row[key+'_proof_sha256'],'Auxiliary proof changed')
 result={'schema':1,'pass':True,'utc':m.utc(),'logical_regular_bytes':1161221073,'images':[{**pins[l],'label':l,'source':str(s.relative_to(ROOT)),'destination':str(d.relative_to(ROOT))} for l,s,d in actions],'frozen_packet':str(packet.relative_to(ROOT)),'archive_sha256':proofs['manifest']['archive_sha256'],'every_body_inode_and_full_mac_metadata_pathset_preserved':True,'original_image_names_absent':True,'source_git_write_or_delete':False,'attributed_bytes_freed':0,'root_owns_deprecated_deletion':True}
 m.guarded_receipt(outfd,'relocation-proof.json',result);os.fchmod(journal,0o400);os.fsync(journal);print(json.dumps({'pass':True,'images_moved':3,'logical_regular_bytes':1161221073}))
except BaseException as exc:
 event({'state':'blocked','error_type':type(exc).__name__,'owner_reconciliation_required':True});raise
finally:
 for fd in (journal,outfd,rootfd):os.close(fd)
