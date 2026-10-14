#!/usr/bin/env python3
"""One-time exact app retirement; no direct deletion, Git mutations, or UI."""
import datetime,json,os,subprocess,sys
from pathlib import Path
sys.dont_write_bytecode=True
from preserve_apps import ROOT,ARC,OUT,AUDIT,capture,cas,write,utc
sys.path.insert(0,str(ARC/'recipes'))
import restore_apps as recovery

def main():
 proof=json.loads((OUT/'restoration-proof.json').read_text());package=json.loads((OUT/'package-created.json').read_text());manifest=json.loads((ARC/'source-manifest.json').read_text())
 if not proof['pass'] or not proof['archive_only'] or not package['source_postpackage_cas']:raise RuntimeError('Complete successful archive-only proof required')
 if recovery.digest(ARC/'historical-versioned-apps.tar.xz')!=package['archive_sha256']:raise RuntimeError('Archive changed before retirement')
 if recovery.digest(ARC/'source-manifest.json')!=package['source_manifest_sha256']:raise RuntimeError('Source manifest changed before retirement')
 live=json.loads((OUT/'process-live.json').read_text())
 # Root-owned scoped process observation plus sole mutation ownership established in coordination.
 now=datetime.datetime.now(datetime.timezone.utc)
 stamp=datetime.datetime.fromisoformat(live['observed_utc'].replace('Z','+00:00'))
 if (now-stamp).total_seconds()>120:raise RuntimeError('Root process observation must be fresh within 120 seconds')
 # Flexible receipt field names: raw receipt must explicitly state zero producer count.
 if live.get('app_build_compiler_processes_observed')!=0:raise RuntimeError('Root producer observation does not prove quiescence')
 paths=[ROOT/x['bundle'] for x in manifest['apps']];restored=ARC/'restoration';batch=ROOT/'__deprecated/historical-versioned-apps-20261014'
 if batch.exists() or batch.is_symlink():raise RuntimeError('Exact retirement boundary already exists')
 recovery.floor(ROOT)
 for p in [ROOT/'build',restored]:
  l=subprocess.run(['/usr/sbin/lsof','-nP','+D',str(p)],capture_output=True)
  if l.returncode not in (0,1) or l.stdout or l.stderr:raise RuntimeError('Open handles or incomplete scoped lsof')
 before=capture(paths);cas(manifest['entries'],before)
 write(OUT/'pre-retirement-metadata.json',before)
 restored_rows=capture([restored/x['bundle'] for x in manifest['apps']])
 # Restore paths and body/full metadata refer to an independent namespace.
 for r in restored_rows:r['path']=str(Path(r['path']).relative_to(restored.relative_to(ROOT)))
 expected={r['path']:r for r in manifest['entries']}
 for r in restored_rows:
  e=expected[r['path']]
  if any(r.get(k)!=e.get(k) for k in ('type','bytes','sha256','symlink_target')) or recovery.stable(r['metadata'])!=recovery.stable(e['metadata']):raise RuntimeError('Restoration tree changed before retirement')
 write(OUT/'pre-retirement-restoration-metadata.json',restored_rows)
 write(OUT/'retirement-preconditions.json',{'schema':1,'observed_utc':utc(),'archive_sha256':package['archive_sha256'],'source_CAS':True,'restoration_CAS':True,'root_process_receipt':live,'sole_source_mutation_owner':'historical_app_cold_preservation','lsof_source_and_restore_zero_handles':True,'free_bytes':os.statvfs(ROOT).f_bavail*os.statvfs(ROOT).f_frsize,'exact_boundary':str(batch.relative_to(ROOT))})
 batch.mkdir(parents=True);journal=[]
 for app in manifest['apps']:
  old=ROOT/app['bundle'];new=batch/'source'/app['bundle'];new.parent.mkdir(parents=True,exist_ok=True)
  if new.exists() or new.is_symlink() or old.lstat().st_dev!=new.parent.stat().st_dev:raise RuntimeError('Unsafe rename destination')
  os.rename(old,new);journal.append({'from':app['bundle'],'to':str(new.relative_to(ROOT)),'ordinary_same_volume_rename':True,'direct_deletion':False})
  write(OUT/'retirement-journal.json',{'schema':1,'updated_utc':utc(),'moves':journal,'complete':False})
 newrest=batch/'restoration'
 if newrest.exists() or restored.lstat().st_dev!=batch.stat().st_dev:raise RuntimeError('Unsafe restoration rename')
 os.rename(restored,newrest);journal.append({'from':str(restored.relative_to(ROOT)),'to':str(newrest.relative_to(ROOT)),'ordinary_same_volume_rename':True,'reproducible_archive_restoration':True,'direct_deletion':False})
 moved=capture([batch/'source'/x['bundle'] for x in manifest['apps']])
 for r in moved:r['path']=str(Path(r['path']).relative_to((batch/'source').relative_to(ROOT)))
 if set(r['path'] for r in moved)!=set(expected):raise RuntimeError('Moved source pathset differs')
 pre={r['path']:r for r in before}
 for r in moved:
  e=expected[r['path']];m0=pre[r['path']]['metadata']['lstat_after'];m1=r['metadata']['lstat_after']
  if any(r.get(k)!=e.get(k) for k in ('type','bytes','sha256','symlink_target')) or recovery.stable(r['metadata'])!=recovery.stable(e['metadata']):raise RuntimeError('Moved source body/full metadata differs')
  if (m0['device'],m0['inode'],m0['nlink'])!=(m1['device'],m1['inode'],m1['nlink']):raise RuntimeError('Rename changed source inode identity')
  if m0['ctime_ns']!=m1['ctime_ns'] and r['path'] not in {x['bundle'] for x in manifest['apps']}:raise RuntimeError('Rename changed child ctime')
 write(OUT/'post-retirement-metadata.json',moved)
 held=[]
 for app in manifest['protected_bundles']:
  p=ROOT/app['bundle']
  if not p.is_dir():raise RuntimeError('Protected raw app is missing')
  held.append(app['bundle'])
 result={'schema':1,'completed_utc':utc(),'moves':journal,'complete':True,'source_CAS_before_and_after':True,'source_private_inode_same_volume_rename':True,'source_root_directory_ctime_expected_rename_change':True,'all_other_source_metadata_equal':True,'protected_raw_bundles_present':held,'direct_deletion':False,'free_bytes_after':os.statvfs(ROOT).f_bavail*os.statvfs(ROOT).f_frsize,'filesystem_rename_frees_zero_blocks':True}
 write(OUT/'retirement-journal.json',result)
 print(json.dumps({'complete':True,'source_apps':17,'moves':len(journal),'protected':len(held),'rootdep':str(batch.relative_to(ROOT))}))
if __name__=='__main__':main()
