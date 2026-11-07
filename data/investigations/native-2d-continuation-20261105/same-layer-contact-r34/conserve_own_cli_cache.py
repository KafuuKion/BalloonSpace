"""One new cold-cache carrier, full independent restore, then exact retirement."""
from pathlib import Path
import datetime,hashlib,json,os,shutil,stat,tarfile,tempfile
H=Path(__file__).resolve().parent;ROOT=next(p for p in H.parents if (p/'Package.swift').is_file());cache=ROOT/'data/build-cache/swiftpm/tasks/native-layer-contact-r34-20261106'
assert not (H/'CACHE-CONSERVATION.json').exists();p=json.loads((H/'PROCESS-CLEANUP.json').read_text());assert p['allKnownGroupsEnded'] and all(x['groupAbsent'] for x in p['ownProcesses'])
assert json.loads((H/'CANDIDATE-DECISION.json').read_text())['decision']=='REJECTED_AS_INSUFFICIENT_NOT_APPLIED'
assert json.loads((H/'diagnose-stalled-r31/RESULT.json').read_text())['run']['exitCode']==0
assert shutil.disk_usage(ROOT).free>14*1024**3
sha=lambda p:hashlib.sha256(Path(p).read_bytes()).hexdigest();rows=[];freeBefore=shutil.disk_usage(ROOT).free
for x in sorted(cache.rglob('*')):
 if x.is_dir():continue
 st=x.stat();assert x.is_file() and not x.is_symlink() and stat.S_ISREG(st.st_mode)
 rows.append({'member':str(x.relative_to(cache)),'bytes':st.st_size,'sha256':sha(x),'mode':stat.S_IMODE(st.st_mode),'mtimeNS':st.st_mtime_ns,'allocatedBytes':st.st_blocks*512})
assert len(rows)>60;carrier=H/'raw/r34-cli-cache.tar.xz';carrier.parent.mkdir(exist_ok=True)
with tarfile.open(carrier,'x:xz',format=tarfile.PAX_FORMAT,preset=9) as t:
 for row in rows:
  q=cache/row['member'];st=q.stat();assert st.st_size==row['bytes'] and st.st_mtime_ns==row['mtimeNS'];t.add(q,arcname=row['member'],recursive=False)
assert carrier.stat().st_size<sum(r['bytes'] for r in rows)*0.65,'compression benefit insufficient; originals retained'
restore=Path(tempfile.mkdtemp(prefix='balloon-r34-cache-restore-'));verified=[]
with tarfile.open(carrier,'r:xz') as t:
 ms=t.getmembers();wanted={r['member']:r for r in rows};assert len(ms)==len(rows) and {m.name for m in ms}==set(wanted)
 for m in ms:
  row=wanted[m.name];assert m.isfile() and not Path(m.name).is_absolute() and '..' not in Path(m.name).parts and m.size==row['bytes'] and m.mode==row['mode'];assert abs(m.mtime-row['mtimeNS']/1e9)<0.000001
  q=restore/m.name;q.parent.mkdir(parents=True,exist_ok=True)
  with t.extractfile(m) as src,q.open('xb') as dst:shutil.copyfileobj(src,dst)
  os.chmod(q,m.mode);os.utime(q,ns=(row['mtimeNS'],row['mtimeNS']));assert sha(q)==row['sha256'] and q.stat().st_size==row['bytes'] and stat.S_IMODE(q.stat().st_mode)==row['mode'] and q.stat().st_mtime_ns==row['mtimeNS'];verified.append(m.name)
assert len(verified)==len(rows)
assert {str(p.relative_to(cache)) for p in cache.rglob('*') if p.is_file()}=={r['member'] for r in rows}
for row in rows:
 q=cache/row['member'];st=q.stat();assert st.st_size==row['bytes'] and st.st_mtime_ns==row['mtimeNS'];q.unlink()
for d in sorted([p for p in cache.rglob('*') if p.is_dir()],key=lambda p:len(p.parts),reverse=True):d.rmdir()
cache.rmdir();shutil.rmtree(restore)
r={'atUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),'status':'NEW_XZ9_CACHE_CARRIER_FULL_RESTORE_THEN_OWN_RECOVERABLE_CACHE_RETIRED','originalRoot':str(cache),'carrier':str(carrier.resolve()),'carrierSHA256':sha(carrier),'carrierBytes':carrier.stat().st_size,'carrierAllocatedBytes':carrier.stat().st_blocks*512,'memberCount':len(rows),'members':rows,'fullIndependentRestoreVerified':True,'restoreOwnTmpRetired':not restore.exists(),'ownOriginalLogicalRetired':sum(x['bytes'] for x in rows),'ownOriginalAllocatedRetired':sum(x['allocatedBytes'] for x in rows),'freeBeforeBytes':freeBefore,'freeAfterBytes':shutil.disk_usage(ROOT).free,'physicalAttribution':'shared Mac; file allocated-byte reduction is not isolated measured physical reclamation','normalRecovery':'extract carrier members into originalRoot in a new absent original task cache root; verify SHA256 and restore manifest mode/mtimeNS; no source/App rebuild needed','executedHostsConservedInCarrier':['continuation-host','candidate-host','diagnose-stalled-r31-host'],'parentProductCoreAndAppsUntouched':True,'pastCarrierRecompression':False,'priorBudgetBytes':536870912,'peakOwnCLICacheBeforeConservation':sum(x['bytes'] for x in rows),'why':'new R34 candidate rejected after96frames, final one-substep causality diagnostic complete; own stopped host/candidateCore/module cache has no current consumer. Preserve exact bytes/metadata before retiring; retain actual R31 native Core, R31/R33 Apps and parent-active rollback inputs in place.'}
(H/'CACHE-CONSERVATION.json').write_text(json.dumps(r,indent=2)+'\n');print(json.dumps({k:r[k] for k in ['status','memberCount','carrierBytes','ownOriginalLogicalRetired','ownOriginalAllocatedRetired','freeBeforeBytes','freeAfterBytes']}))
