#!/usr/bin/env python3
"""Bounded single-worker preservation of the exact audit-selected 17 historical apps."""
import datetime,hashlib,json,os,shutil,stat,subprocess,sys,tarfile
from pathlib import Path
sys.dont_write_bytecode=True
ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/report/historical-app-cold-preservation'
ARC=ROOT/'data/archives/historical-versioned-apps-20261014'
AUDIT=ROOT/'data/investigations/storage-consolidation-20261014/report/final-hot-storage-audit'
sys.path.insert(0,str(ARC/'recipes'))
import capture_source_metadata as cap
import restore_apps as recovery

def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def write(path,obj):path.write_text(json.dumps(obj,indent=2)+'\n')
def capture(paths):
 rows=[]
 def walk(p):
  m=cap.capture_path_nofollow(p);l=m['lstat_after'];r={'path':str(p.relative_to(ROOT)),'type':l['type'],'metadata':m}
  if l['type']=='regular_file':
   if l['nlink']!=1:raise RuntimeError('Source regular file not private: '+str(p))
   r.update(bytes=l['size_bytes'],sha256=recovery.digest(p))
   after=cap.capture_path_nofollow(p)
   if recovery.stable(m)!=recovery.stable(after) or l['inode']!=after['lstat_after']['inode'] or l['ctime_ns']!=after['lstat_after']['ctime_ns']:raise RuntimeError('Source changed during body capture')
  elif l['type']=='symlink':r['symlink_target']=m['symlink_target']
  elif l['type']!='directory':raise RuntimeError('Unsupported source filesystem type')
  rows.append(r)
  if l['type']=='directory':
   for q in sorted(p.iterdir()):walk(q)
 for p in paths:walk(p)
 return rows

def cas(expected,actual):
 a={r['path']:r for r in actual};e={r['path']:r for r in expected}
 if set(a)!=set(e):raise RuntimeError('Source pathset changed')
 for path,row in e.items():
  current=a[path]
  for field in ('type','bytes','sha256','symlink_target'):
   if row.get(field)!=current.get(field):raise RuntimeError('Source body/type changed '+path)
  x,y=row['metadata'],current['metadata']
  if recovery.stable(x)!=recovery.stable(y):raise RuntimeError('Source metadata changed '+path)
  for field in ('device','inode','ctime_ns','nlink'):
   if x['lstat_after'][field]!=y['lstat_after'][field]:raise RuntimeError('Source identity changed '+path+' '+field)
 return True

def main():
 arc=ARC/'historical-versioned-apps.tar.xz'
 if arc.exists() or (ARC/'source-manifest.json').exists():raise RuntimeError('Package outputs already exist; do not overwrite')
 review=json.loads((AUDIT/'build-app-disposition-review.json').read_text())
 apps=[x for x in review['apps'] if x['disposition'].startswith('potential')]
 protected=[x for x in review['apps'] if not x['disposition'].startswith('potential')]
 if len(apps)!=17 or sum(x['bytes'] for x in apps)!=272363648 or len(protected)!=5:raise RuntimeError('Unexpected exact candidate set')
 paths=[ROOT/x['bundle'] for x in apps];recovery.floor(ROOT,272363648)
 handles=subprocess.run(['/usr/sbin/lsof','-nP','+D',str(ROOT/'build')],capture_output=True)
 if handles.returncode not in (0,1) or handles.stdout or handles.stderr:raise RuntimeError('Open handles or incomplete source lsof scan')
 write(OUT/'preflight.json',{'schema':1,'observed_utc':utc(),'source_owner':'historical_app_cold_preservation','candidate_bundles':17,'protected_bundles':5,'lsof_build_rc':handles.returncode,'lsof_output_bytes':len(handles.stdout),'process_receipt':'../final-hot-storage-audit/root-project-process-live.json','free_bytes':os.statvfs(ROOT).f_bavail*os.statvfs(ROOT).f_frsize,'no_ui':True})
 print(json.dumps({'stage':'capture','bundles':17}),flush=True)
 rows=capture(paths)
 oldaudit=json.loads((AUDIT/'build-app-package-audit.json').read_text());old={x['bundle']:x for x in oldaudit['apps']}
 bypath={r['path']:r for r in rows}
 for app in apps:
  for pin in old[app['bundle']]['members']:
   row=bypath[app['bundle']+'/'+pin['path']];m=row['metadata']['lstat_after']
   if row['type']!='regular_file':raise RuntimeError('Audit member type differs')
   if row['bytes']!=pin['size'] or row['sha256']!=pin['sha256']:raise RuntimeError('Fresh body differs from audit pin')
   if any(m[f]!=pin[f] for f in ('mode','uid','gid','mtime_ns')):raise RuntimeError('Fresh member metadata differs from audit pin')
  v=subprocess.run(['/usr/bin/codesign','--verify','--deep','--strict',str(ROOT/app['bundle'])],capture_output=True)
  if v.returncode:raise RuntimeError('Original signature no longer verifies')
 manifest={'schema':1,'captured_utc':utc(),'scope':'17 unique historical signed app trees; complete binary preservation, unknown exact compiler/profile, no rebuildability claim','audit_review_sha256':recovery.digest(AUDIT/'build-app-disposition-review.json'),'audit_package_sha256':recovery.digest(AUDIT/'build-app-package-audit.json'),'apps':apps,'protected_bundles':protected,'entries':rows,'restorable_fields':['entry_type','body_sha256','mode','uid','gid','nanosecond_mtime_atime_birthtime','flags','acl','opaque_xattrs','symlink_target'],'source_identity_fields':['device','inode','ctime_ns','nlink'],'identity_not_recreated':['device','inode','ctime_ns','allocated_blocks'],'atime_policy':'Captured original normative atime restored immediately per entry; later reader atime is volatile'}
 write(ARC/'source-manifest.json',manifest);write(OUT/'source-before-metadata.json',rows)
 controls={'control/source-manifest.json':(ARC/'source-manifest.json').read_bytes(),'control/audit-package.json':json.dumps({'apps':[old[x['bundle']] for x in apps]},indent=2).encode(),'control/audit-disposition.json':(AUDIT/'build-app-disposition-review.json').read_bytes()}
 members={}
 env=dict(os.environ,COPYFILE_DISABLE='1')
 print(json.dumps({'stage':'xz9','entries':len(rows),'regular_bytes':sum(r.get('bytes',0) for r in rows)}),flush=True)
 with arc.open('xb') as dst:
  proc=subprocess.Popen([shutil.which('xz'),'-9','-T1','-c'],stdin=subprocess.PIPE,stdout=dst,stderr=subprocess.PIPE,env=env)
  with tarfile.open(fileobj=proc.stdin,mode='w|',format=tarfile.PAX_FORMAT) as t:
   import io
   for name,data in controls.items():
    ti=tarfile.TarInfo(name);ti.size=len(data);ti.mode=0o600;t.addfile(ti,io.BytesIO(data));members[name]={'type':'regular_file','bytes':len(data),'sha256':hashlib.sha256(data).hexdigest()}
   for r in rows:
    name='payload/'+r['path'];l=r['metadata']['lstat_after'];ti=tarfile.TarInfo(name);ti.mode=l['mode'];ti.uid=l['uid'];ti.gid=l['gid'];ti.mtime=l['mtime_ns']//10**9
    pin={'type':r['type']}
    if r['type']=='directory':ti.type=tarfile.DIRTYPE;t.addfile(ti)
    elif r['type']=='symlink':ti.type=tarfile.SYMTYPE;ti.linkname=r['symlink_target'];pin['symlink_target']=r['symlink_target'];t.addfile(ti)
    else:
     ti.size=r['bytes'];pin.update(bytes=r['bytes'],sha256=r['sha256'])
     with (ROOT/r['path']).open('rb') as src:t.addfile(ti,src)
    members[name]=pin
  proc.stdin.close();error=proc.stderr.read();rc=proc.wait()
  if rc:raise RuntimeError('xz9 failed: '+error.decode())
 subprocess.run([shutil.which('xz'),'-t',str(arc)],check=True)
 digest=recovery.digest(arc);member_manifest={'schema':1,'archive_sha256':digest,'members':members};write(ARC/'archive-member-manifest.json',member_manifest)
 write(OUT/'package-created.json',{'schema':1,'created_utc':utc(),'archive':str(arc.relative_to(ROOT)),'archive_bytes':arc.stat().st_size,'archive_sha256':digest,'source_manifest_sha256':recovery.digest(ARC/'source-manifest.json'),'archive_member_manifest_sha256':recovery.digest(ARC/'archive-member-manifest.json'),'xz_level':9,'xz_threads':1,'xz_integrity_pass':True,'entry_count':len(rows),'regular_bytes':sum(r.get('bytes',0) for r in rows),'source_postpackage_cas':cas(rows,capture(paths))})
 print(json.dumps({'stage':'packaged','archive_sha256':digest,'archive_bytes':arc.stat().st_size}),flush=True)
if __name__=='__main__':main()
