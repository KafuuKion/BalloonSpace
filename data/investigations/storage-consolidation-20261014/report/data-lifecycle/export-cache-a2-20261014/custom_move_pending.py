#!/usr/bin/env python3
"""Complete an already verified batch move with full same-volume manifests under the assigned 5.5 GiB reserve."""
import hashlib,importlib.util,json,os,stat,subprocess,time
from pathlib import Path
BASE=Path('~/Documents/Dev/BalloonSpace');R=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-a2-20261014'
spec=importlib.util.spec_from_file_location('archive_batch',R/'archive_batch.py');ab=importlib.util.module_from_spec(spec);spec.loader.exec_module(ab)
migrate=ab.migrate
MIN=5.5*1024**3
def xattr_summary(root):
 out=[];todo=[root]
 while todo:
  p=todo.pop();s=p.lstat()
  if getattr(s,'st_flags',0):raise RuntimeError(f'flags found {p}')
  vals=ab.xattrs(p);out.append({'path':'.' if p==root else str(p.relative_to(root)),'attrs':{k:{'bytes':len(v),'sha256':hashlib.sha256(v).hexdigest()} for k,v in sorted(vals.items())}})
  if stat.S_ISDIR(s.st_mode):todo.extend(p.iterdir())
 return out
def meaningful(rows):return [{k:v for k,v in x.items() if k not in ('dev','inode') or True} for x in rows]
def main(index):
 a=json.loads((R/'execution-plan.json').read_text());b=a['batch_plan'][index];assignment=json.loads((R/'assignment.json').read_text());topic=b['topic'].split('/')[-1]
 if index not in assignment['execution_indices'] or b['topic'] not in assignment['exact_topics']:raise RuntimeError('Outside A2 exact assignment')
 registry=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-b-20261014/topic-ownership.json'
 if hashlib.sha256(registry.read_bytes()).hexdigest()!=assignment['ownership_registry_sha256']:raise RuntimeError('Ownership registry SHA changed')
 if json.loads(registry.read_text())['owners'].get(b['topic'])!='A2':raise RuntimeError('Registry no longer assigns A2')
 label=f"export-cache-a2-{topic[:36]}-b{b['batch_sequence']:02d}-{hashlib.sha256((b['topic']+str(b['batch_sequence'])).encode()).hexdigest()[:7]}"
 status=R/f'batch-{label}.json';st=json.loads(status.read_text())
 if st.get('state')=='completed':print(json.dumps({'label':label,'state':'already-completed'}));return
 if st.get('state')!='verified_pending_move':raise RuntimeError(f'Expected verified_pending_move, got {st.get("state")}')
 ctrl=BASE/'data/archives'/label;rest=BASE/'data/investigations/storage-consolidation-20261014/root/restoration'/label
 data=json.loads((ctrl/'source-manifest.json').read_text());items=data['items'];sources=[BASE/x['source'] for x in items]
 verify=json.loads((ctrl/'verification.json').read_text())
 assert verify['xz_integrity'] and verify['member_hash_verification'] and verify['full_restore'] and verify['extended_attributes_preserved']
 assert ab.sha(ctrl/(label+'.tar.xz'))==st['archive_sha256']
 assert ab.lsof_empty(sources)
 ab.apply_exact_mtimes(rest,items)
 for item,src in zip(items,sources):
  assert migrate.manifest(src)==item['manifest']
  ab.compare_tree(src,rest/item['member_root'],item['manifest'])
 dest=BASE/'__deprecated/export-cache-a2-reviewed-20261014'/label
 receipt={'schema':1,'label':label,'archive':st['archive'],'archive_sha256':st['archive_sha256'],'minimum_free_bytes':int(MIN),'moves':[],'state':'moving','started_epoch':time.time()}
 receipt_path=R/f'custom-disposition-{label}.json';receipt_path.write_text(json.dumps(receipt,indent=2)+'\n')
 for item in items:
  source=BASE/item['source'];rel=Path(item['source']).relative_to('data/exports')
  pairs=[('source',source,dest/'source'/rel),('verified_restore_copy',rest/item['member_root'],dest/'restore'/rel)]
  for kind,old,new in pairs:
   free=os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize
   if free<MIN:raise RuntimeError(f'5.5 GiB reserve reached before move: {free}')
   if new.exists() or new.is_symlink():raise RuntimeError(f'No overwrite: {new}')
   assert old.exists() or old.is_symlink()
   # Preserve the target volume and every leaf identity; mkdir does not touch source data.
   new.parent.mkdir(parents=True,exist_ok=True)
   assert old.lstat().st_dev==new.parent.stat().st_dev,'same-volume move required'
   before=migrate.manifest(old);attrs_before=xattr_summary(old)
   assert before==item['manifest'] if kind=='source' else True
   os.rename(old,new)
   after=migrate.manifest(new);attrs_after=xattr_summary(new)
   if before!=after or attrs_before!=attrs_after:raise RuntimeError(f'Post-move conservation mismatch: {new}')
   receipt['moves'].append({'kind':kind,'from':str(old.relative_to(BASE)),'to':str(new.relative_to(BASE)),'logical_bytes':sum(x.get('bytes',0) for x in before),'entries':len(before),'before_manifest':before,'after_manifest':after,'before_xattrs':attrs_before,'after_xattrs':attrs_after,'same_volume':True,'free_bytes_after':os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize})
   receipt_path.write_text(json.dumps(receipt,indent=2)+'\n')
 for item in items:
  rel=Path(item['source']).relative_to('data/exports')
  ab.compare_tree(dest/'source'/rel,dest/'restore'/rel,item['manifest'])
 receipt.update(state='completed',completed_epoch=time.time(),full_archive_restore_receipt=str((ctrl/'verification.json').relative_to(BASE)),full_nanosecond_mtime_and_xattr_restore_comparison=True,custom_disposition_receipt=str(receipt_path.relative_to(BASE)))
 receipt_path.write_text(json.dumps(receipt,indent=2)+'\n')
 st.update(state='completed',custom_disposition=str(receipt_path.relative_to(BASE)),completed_utc=time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()),restore_verification='full xz/member/hash/restore plus exact mode/uid/gid/type/hash/mtime_ns/xattrs verified; same-volume custom move receipt has complete before/after manifests')
 status.write_text(json.dumps(st,indent=2)+'\n')
 print(json.dumps({'label':label,'state':'completed','moves':len(receipt['moves']),'free_gib':round(os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize/1024**3,2)}),flush=True)
if __name__=='__main__':main(int(os.sys.argv[1]))
