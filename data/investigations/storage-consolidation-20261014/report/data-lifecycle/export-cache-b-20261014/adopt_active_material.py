#!/usr/bin/env python3
"""Adopt workerA's sealed active-material archive/restore into B's exact source-disposal scope."""
import ctypes,hashlib,importlib.util,json,os,stat,subprocess,time
from pathlib import Path
BASE=Path('~/Documents/Dev/BalloonSpace');R=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-b-20261014'
label='active-material-native-cache-trees-20261014';archive_dir=BASE/'data/archives'/label
archive=archive_dir/(label+'.tar.xz');manifest_file=archive_dir/'source-manifest.json';restore=BASE/'data/investigations/storage-consolidation-20261014/root/restoration'/label
sha_expected='9c888e6e10c389f1dfd13335242e91140af00f447235a7619fccd881ffd34fea'
spec=importlib.util.spec_from_file_location('migrate',BASE/'data/investigations/storage-consolidation-20261014/root/migrate.py');migrate=importlib.util.module_from_spec(spec);spec.loader.exec_module(migrate)
lib=ctypes.CDLL(None,use_errno=True)
lib.listxattr.argtypes=[ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_int];lib.listxattr.restype=ctypes.c_ssize_t
lib.getxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];lib.getxattr.restype=ctypes.c_ssize_t
def ck(n):
 if n<0:raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()))
 return n
def xattrs(p):
 n=ck(lib.listxattr(os.fsencode(p),None,0,1));buf=ctypes.create_string_buffer(n);got=ck(lib.listxattr(os.fsencode(p),buf,n,1)) if n else 0
 out={}
 for name in [z.decode() for z in buf.raw[:got].split(b'\0') if z] if n else []:
  size=ck(lib.getxattr(os.fsencode(p),name.encode(),None,0,0,1));v=ctypes.create_string_buffer(size);n2=ck(lib.getxattr(os.fsencode(p),name.encode(),v,size,0,1)) if size else 0;out[name]=v.raw[:n2]
 return out
def digest(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(8*1024*1024),b''):h.update(b)
 return h.hexdigest()
def lsof_empty(root):
 p=subprocess.run(['lsof','+D',str(root)],capture_output=True,text=True)
 lines=p.stdout.splitlines()
 nonheader=lines[1:] if lines and lines[0].startswith('COMMAND') else lines
 if p.returncode not in (0,1) or nonheader:raise RuntimeError(f'Open source entries under {root}: {p.stdout[:1000]} {p.stderr[:1000]}')
 return {'path':str(root.relative_to(BASE)),'returncode':p.returncode,'stdout':p.stdout,'stderr':p.stderr,'open_entries':len(nonheader)}
def apply_mtimes(root,items):
 for item in items:
  member=root/item['member_root']
  for r in item['manifest']:
   p=member if r['path']=='.' else member/r['path']
   os.utime(p,ns=(r['mtime_ns'],r['mtime_ns']),follow_symlinks=False)
def compare(source,restored,rows):
 exp=[{k:v for k,v in r.items() if k not in ('dev','inode')} for r in rows]
 got=[{k:v for k,v in r.items() if k not in ('dev','inode')} for r in migrate.manifest(restored)]
 if exp!=got:raise RuntimeError(f'Full restored metadata/hash mismatch: {source}')
 for row in rows:
  a=source if row['path']=='.' else source/row['path'];b=restored if row['path']=='.' else restored/row['path']
  if xattrs(a)!=xattrs(b):raise RuntimeError(f'xattr mismatch: {a}')
  for p in (a,b):
   s=p.lstat()
   if s.st_uid!=504 or s.st_gid!=20 or getattr(s,'st_flags',0):raise RuntimeError(f'owner/flags mismatch {p}')

def main():
 if (R/'batch-active-material-adoption.json').exists():raise RuntimeError('Adoption report already exists; refusing duplicate move')
 before_free=os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize
 assert before_free>10*1024**3
 assert archive.exists() and manifest_file.exists() and restore.is_dir()
 assert digest(archive)==sha_expected
 subprocess.run(['/opt/homebrew/bin/xz','-t',str(archive)],check=True)
 vm=json.loads((archive_dir/'verification.json').read_text());assert vm['xz_integrity'] and vm['member_hash_verification'] and vm['full_restore'] and vm['extended_attributes_preserved']
 data=json.loads(manifest_file.read_text());items=data['items'];sources=[BASE/x['source'] for x in items]
 expected=['data/exports/active-material-capture-native-2026-10-08/stage/active-material-private-01/.build','data/exports/active-material-capture-native-2026-10-08/stage/active-material-private-01/.cache','data/exports/active-material-capture-native-2026-10-08/stage/active-material-private-01/.home/Library/Caches','data/exports/active-material-capture-native-2026-10-08/stage/active-material-private-timing-r1-01/.build','data/exports/active-material-capture-native-2026-10-08/stage/active-material-private-timing-r1-01/.cache','data/exports/active-material-capture-native-2026-10-08/stage/active-material-private-timing-r1-01/.home/Library/Caches']
 assert [x['source'] for x in items]==expected
 lsof=[lsof_empty(s) for s in sources]
 apply_mtimes(restore,items)
 for x,s in zip(items,sources):compare(s,restore/x['member_root'],x['manifest'])
 # Queue identity is explicitly unverified. Preserve as cold evidence; infer no compiler/profile from names.
 q=json.loads((BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-lifecycle-20261014/compiler-output-batch-plan.json').read_text())
 identities=[{'path':p,'source_identity':next(z.get('source_identity') for z in q['items'] if z['path']==p),'recovery':next(z.get('recovery') for z in q['items'] if z['path']==p)} for p in expected]
 dest=BASE/'__deprecated/export-cache-b-reviewed-20261014'/('export-cache-b-'+label)
 moves=[]
 for x in items:
  src=BASE/x['source'];rel=Path(x['source']).relative_to('data/exports');dst=dest/'source'/rel
  migrate.move(str(src),str(dst),label+'-'+hashlib.sha256(str(rel).encode()).hexdigest()[:6]+'-source')
  moves.append({'kind':'source','from':x['source'],'to':str(dst.relative_to(BASE))})
  rst=restore/x['member_root'];rdst=dest/'restore'/rel
  migrate.move(str(rst),str(rdst),label+'-'+hashlib.sha256(str(rel).encode()).hexdigest()[:6]+'-restore')
  moves.append({'kind':'verified_restore_copy','from':str(rst.relative_to(BASE)),'to':str(rdst.relative_to(BASE))})
 for x in items:
  rel=Path(x['source']).relative_to('data/exports');compare(dest/'source'/rel,dest/'restore'/rel,x['manifest'])
 out={'schema':1,'label':label,'topic':'data/exports/active-material-capture-native-2026-10-08','queue_batch_sequence':1,'queue_sha256':hashlib.sha256((BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-lifecycle-20261014/compiler-output-batch-plan.json').read_bytes()).hexdigest(),'archive_sha256':sha_expected,'archive_bytes':archive.stat().st_size,'logical_bytes':1261022289,'queue_source_identity':'Not normalized in reviewed small package notes; original source/profile identity remains unverified for this inventory entry. Cold valuable evidence; do not infer profile from directory names.','workerA_independent_receipt':'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-lifecycle-20261014/active-material-native-cache-trees-20261014-independent-validation.json','workerA_independent_findings':{'full_restore':True,'independent_fresh_source_restore_checks':27112,'mismatches':0,'lsof_empty':True,'acl_entries':0,'xattrs':0},'fresh_pre_move_lsof':lsof,'exact_nanosecond_mtime_reapplied_and_verified':True,'full_filetype_mode_uid_gid_sha256_and_xattr_comparison':True,'moves':moves,'state':'completed','before_free_bytes':before_free,'after_free_bytes':os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize,'completed_epoch':time.time()}
 (R/'batch-active-material-adoption.json').write_text(json.dumps(out,indent=2)+'\n')
 print(json.dumps({'state':'completed','label':label,'bytes':out['logical_bytes'],'roots':len(items),'free_gib':round(out['after_free_bytes']/1024**3,2)}))
if __name__=='__main__':main()
