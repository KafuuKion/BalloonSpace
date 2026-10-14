from pathlib import Path
import json,os,datetime,importlib.util
root=Path.cwd();r=root/'data/investigations/donut-native-gpu-20261015/v2';rep=root/'data/investigations/storage-consolidation-20261014/report/donut-postrelease-storage/v2-review';dep=root/'__deprecated/donut-v2-postrelease-storage-20261014'
assert not dep.exists()
spec=importlib.util.spec_from_file_location('restore',r/'source/restore_postrelease.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
inv=json.loads((rep/'inventory-before.json').read_text());kept=json.loads((r/'preservation/POSTRELEASE-METADATA.json').read_text());real=rep/'full-restore-test'/r.name
assert '"failures": []' in (rep/'full-restoration.log').read_text()
paths=['results','build','inputs','prepared/operation-model','preservation/fresh-readback.tar.xz','preservation/closeout-fresh-readback.tar.xz','preservation/POSTRELEASE-METADATA.json']
if (r/'source/__pycache__').exists():paths.append('source/__pycache__')
records=[]; allfiles=[]
for rel in paths:
 p=r/rel;assert p.exists(),rel
 fs=[p] if p.is_file() else [x for x in p.rglob('*') if x.is_file()]
 rows=[]
 for f in fs:
  n=str(f.relative_to(r));actual=m.metadata(f)
  if n in inv:assert actual==inv[n],n
  if n in kept:
   assert m.metadata(real/n)==kept[n],n;klass='full-body-and-metadata-real-restoration'
  elif rel=='preservation/POSTRELEASE-METADATA.json':
   assert m.digest(f)==m.digest(rep/'full-restore-test/POSTRELEASE-METADATA.json');klass='identical-supplement-member'
  elif rel.startswith('preservation/'):
   orig='BalloonSpace-Donut-native-v2-operation-model-failure-20261014.tar.xz' if f.name=='fresh-readback.tar.xz' else 'BalloonSpace-Donut-native-v2-operation-failure-closeout-20261014.tar.xz'
   assert m.digest(f)==m.digest(r/'preservation'/orig);klass='identical-retained-cold-carrier'
  else:
   assert rel in ['build','source/__pycache__'],(n,rel);klass='reproducible-exact-input-and-toolchain-or-python-bytecode'
  rows.append({'oldPath':str(f.relative_to(root)), 'newPath':str((dep/'originals'/rel/f.relative_to(p) if p.is_dir() else dep/'originals'/rel).relative_to(root)), 'classification':klass,'before':actual})
 records.append({'oldPath':str(p.relative_to(root)),'newPath':str((dep/'originals'/rel).relative_to(root)),'files':len(rows),'bytes':sum(v['before']['bytes'] for v in rows)});allfiles+=rows
(dep/'originals').mkdir(parents=True)
for rec in records:
 a=root/rec['oldPath'];b=root/rec['newPath'];b.parent.mkdir(parents=True,exist_ok=True);a.rename(b)
for row in allfiles:
 after=m.metadata(root/row['newPath']);assert after==row['before'],row['newPath'];row['after']=after
(rep/'moved-files.json').write_text(json.dumps(allfiles,indent=2)+'\n')
# Rehearsal directories contain no unique bodies: verified main/member input, exact current restoration, closeout restoration.
restores=[]
for name in ['body-restore-test','full-restore-test','closeout-restore-test']:
 p=rep/name;bs=sum(f.stat().st_size for f in p.rglob('*') if f.is_file());count=sum(f.is_file() for f in p.rglob('*'))
 d=dep/'verified-restoration-materializations'/name;d.parent.mkdir(parents=True,exist_ok=True);p.rename(d)
 restores.append({'oldPath':str(p.relative_to(root)),'newPath':str(d.relative_to(root)),'files':count,'bytes':bs,'classification':'redundant-verified-real-restoration-materialization'})
summary={'schema':1,'utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'batch':str(dep.relative_to(root)),'state':'MOVED_VERIFIED_ROOT_DELETION_ONLY','originalMoves':records,'originalFiles':len(allfiles),'originalBytes':sum(v['bytes'] for v in records),'restorationMoves':restores,'restorationBytes':sum(v['bytes'] for v in restores),'movedFilesManifestSHA256':m.digest(rep/'moved-files.json'),'allMovedOriginalBodiesAndMetadataIdentical':True,'valuableRestorationPassed':{'paths':len(kept),'files':sum(v['type']=='file' for v in kept.values()),'modeUIDgidNSmtimeFlagsAllKnownAttrs':True},'valuableDataSurvivesOutsideDeprecated':True,'rootDeletionAuthorization':'Only root owner deletes exact batch after reviewing receipts; this worker performed no deletion.'}
(rep/'retirement.json').write_text(json.dumps(summary,indent=2)+'\n');print(json.dumps({k:v for k,v in summary.items() if k not in ['originalMoves','restorationMoves']}))
