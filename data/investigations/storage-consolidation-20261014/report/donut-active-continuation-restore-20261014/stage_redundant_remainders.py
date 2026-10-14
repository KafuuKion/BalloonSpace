from pathlib import Path
import json,os,importlib.util,datetime
project=Path.cwd();report=project/'data/investigations/storage-consolidation-20261014/report/donut-active-continuation-restore-20261014';dep=project/'__deprecated/donut-active-continuation-restore-remainders-20261014';topic=project/'data/investigations/donut-native-gpu-20261015'
spec=importlib.util.spec_from_file_location('metadata',topic/'source/restore_postrelease.py');m=importlib.util.module_from_spec(spec);spec.loader.exec_module(m)
assert not dep.exists()
files=[];moves=[]
for phase,name in [('v1','donut-native-gpu-20261015'),('v2','v2')]:
 p=report/(phase+'-restored');root=p/name;meta=json.loads((p/'POSTRELEASE-METADATA.json').read_text());pins=json.loads((root/'PRESERVATION-PAYLOADS.json').read_text())
 rows=[]
 for f in sorted(p.rglob('*')):
  if not f.is_file():continue
  n=str(f.relative_to(p));actual=m.metadata(f)
  if f==p/'POSTRELEASE-METADATA.json':basis='sealed-supplement-metadata-member'
  else:
   rel=str(f.relative_to(root))
   if rel in meta:
    assert actual==meta[rel],rel;basis='composite-current-snapshot-body-and-metadata'
   else:
    assert rel in pins and actual['sha256']==pins[rel]['sha256'] and actual['bytes']==pins[rel]['bytes'],rel;basis='verified-main-member-retained-in-carrier'
  rows.append({'phase':phase,'scratchRelative':n,'before':actual,'redundancyProof':basis})
 dest=dep/(phase+'-restored');dest.parent.mkdir(parents=True,exist_ok=True);assert p.stat().st_dev==dest.parent.stat().st_dev;p.rename(dest)
 for row in rows:
  f=dest/row['scratchRelative'];after=m.metadata(f);assert after==row['before'];row['after']=after;row['deprecatedPath']=str(f.relative_to(project))
 files+=rows;moves.append({'oldPath':str(p.relative_to(project)),'newPath':str(dest.relative_to(project)),'files':len(rows),'bytes':sum(x['before']['bytes'] for x in rows)})
(report/'redundant-remainder-files.json').write_text(json.dumps(files,indent=2)+'\n')
s={'utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'exactBatch':str(dep.relative_to(project)),'scope':'Only verified redundant restoration scratch remainders; no active-topic payload retired','moves':moves,'files':len(files),'bytes':sum(x['bytes'] for x in moves),'allBodiesAndMetadataUnchangedByMove':True,'manifestSHA256':m.digest(report/'redundant-remainder-files.json'),'workerDeletedNothing':True,'rootOnlyDeletion':True}
(report/'redundant-remainder-disposition.json').write_text(json.dumps(s,indent=2)+'\n');print(json.dumps(s))
