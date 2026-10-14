from pathlib import Path
import importlib.util,json,os,ctypes,datetime
project=Path.cwd();topic=project/'data/investigations/donut-native-gpu-20261015';report=project/'data/investigations/storage-consolidation-20261014/report/donut-active-continuation-restore-20261014'
spec=importlib.util.spec_from_file_location('metadata',topic/'source/restore_postrelease.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
protected={}
for base in [topic,topic/'v2']:
 for p in base.rglob('*'):
  if p.is_file() and (p.parent==base and p.name in ['COMPLETED.json','RUNNING.json','RESERVED.json','CONTRACT.md','CONTRACT-pre-GPU.md','FIRST-FAILURE.md','README.md','RESULTS.md','BUILD-CACHE.json'] or 'source' in p.relative_to(base).parts):protected[str(p.relative_to(project))]=m.digest(p)
lib=ctypes.CDLL('/usr/lib/libSystem.B.dylib',use_errno=True);lib.renamex_np.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_uint];lib.renamex_np.restype=ctypes.c_int
plan={'v1':['inputs','prepared/current-v1-final','prepared/impulses','build'],'v2':['inputs','prepared/operation-model','build']};moves=[];files=[]
for phase,paths in plan.items():
 current=topic if phase=='v1' else topic/'v2';scratch=report/(phase+'-restored');restored=scratch/current.name
 assert '"failures": []' in (report/(phase+'-restore.log')).read_text()
 inventory=json.loads((scratch/'POSTRELEASE-METADATA.json').read_text())
 for name in paths:
  source=restored/name;dest=current/name
  assert source.is_dir(),source
  assert not dest.exists(),('refuse existing',dest)
  dest.parent.mkdir(parents=True,exist_ok=True)
  assert source.stat().st_dev==dest.parent.stat().st_dev,'require same volume'
  members=[source]+sorted(source.rglob('*')); rows=[]
  for p in members:
   n=str(p.relative_to(restored));actual=m.metadata(p);assert actual==inventory[n],n
   rows.append({'phase':phase,'relativePath':n,'currentPath':str((current/n).relative_to(project)),'before':actual})
  rc=lib.renamex_np(os.fsencode(source),os.fsencode(dest),4)
  if rc:raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()),str(dest))
  for row in rows:
   after=m.metadata(project/row['currentPath']);assert after==row['before'],row['currentPath'];row['after']=after
  files+=rows; moves.append({'phase':phase,'currentPath':str(dest.relative_to(project)),'paths':len(rows),'files':sum(v['before']['type']=='file' for v in rows),'bytes':sum(v['before'].get('bytes',0) for v in rows),'sameVolumeRenameExclusive':True})
for p,h in protected.items():assert m.digest(project/p)==h,p
(report/'restored-paths.json').write_text(json.dumps(files,indent=2)+'\n');(report/'protected-source-and-receipts.json').write_text(json.dumps(protected,indent=2)+'\n')
summary={'utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'state':'CURRENT_CONTINUATION_FILES_READY','workflow':'parent-level active; this does not close overall GPU workflow','moves':moves,'paths':len(files),'files':sum(v['before']['type']=='file' for v in files),'bytes':sum(v['before'].get('bytes',0) for v in files),'fullBodyAndMetadataEquality':True,'protectedSourceContractsFrozenCompletionUntouched':True,'manifestSHA256':m.digest(report/'restored-paths.json'),'notRestored':['v1 raw results and precursor current-v1/current-v1b tables remain cold','v1 Core/CPU objects and SDK module cache were reproducible and excluded from conservation; future owner rebuilds exact pinned source/commands','v2 SDK module cache and active primitive block were reproducible and excluded; future owner rebuilds from exact compiler/primitive recipes'],'mutationOwnership':'released after this atomic selection; no further topic mutations by worker'}
(report/'READY.json').write_text(json.dumps(summary,indent=2)+'\n');print(json.dumps(summary))
