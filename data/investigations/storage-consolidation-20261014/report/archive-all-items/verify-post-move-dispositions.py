#!/usr/bin/env python3
"""Verify moved historical archive files against their pre-move manifest."""
import hashlib,json,os,stat,subprocess
from pathlib import Path
from datetime import datetime,timezone
BASE=Path('~/Documents/Dev/BalloonSpace')
R=BASE/'data/investigations/storage-consolidation-20261014/report/archive-all-items'
A=json.loads((R/'archive-all-items.json').read_text())
P=json.loads((R/'disposition-move-plan.json').read_text())
M=json.loads((R/'move-receipts-summary.json').read_text())
PROOF=json.loads((R/'unique-capsule-full-metadata-proof.json').read_text())
DEP=BASE/'__deprecated/archive-all-items-reviewed-20261014'

def sha(path):
 h=hashlib.sha256()
 with open(path,'rb') as f:
  for b in iter(lambda:f.read(1024*1024),b''):h.update(b)
 return h.hexdigest()
def xattrs(path):
 import ctypes
 lib=ctypes.CDLL(None,use_errno=True);lib.listxattr.argtypes=[ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_int];lib.listxattr.restype=ctypes.c_ssize_t;lib.getxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];lib.getxattr.restype=ctypes.c_ssize_t
 def ck(n):
  if n<0:raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()))
  return n
 b=os.fsencode(path);n=ck(lib.listxattr(b,None,0,1));buf=ctypes.create_string_buffer(n);g=ck(lib.listxattr(b,buf,n,1));names=[v.decode() for v in buf.raw[:g].split(b'\0') if v];out={}
 for name in names:
  n=ck(lib.getxattr(b,name.encode(),None,0,0,1));v=ctypes.create_string_buffer(n);g=ck(lib.getxattr(b,name.encode(),v,n,0,1));raw=v.raw[:g];out[name]={'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}
 return out
def meta(path):
 s=path.lstat();return {'bytes':s.st_size,'sha256':sha(path),'mode':oct(stat.S_IMODE(s.st_mode)),'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'flags':subprocess.run(['/usr/bin/stat','-f','%Sf',str(path)],capture_output=True,text=True,check=True).stdout.strip(),'acl_entries':max(0,len(subprocess.run(['/bin/ls','-lde',str(path)],capture_output=True,text=True,check=True).stdout.splitlines())-1),'xattrs':xattrs(path)}
# All move receipts are verified by the canonical helper.
assert len(M['moves'])==196 and M['verified']
for move in M['moves']:
 receipt=json.loads((BASE/move['receipt']).read_text());assert receipt['state']=='verified' and receipt['old']==str(BASE/move['old']) and receipt['new']==str(BASE/move['new'])
# Duplicates: exact surviving replacements and old archive copy metadata are both checked.
dupes=[]
for item in P['exact_duplicate_files']:
 src=item['source'];dest=BASE/item['destination'];assert not (BASE/src['path']).exists()
 actual=meta(dest)
 for k in ('bytes','sha256','mode','uid','gid','mtime_ns','flags','acl_entries','xattrs'):assert actual[k]==src[k],(src['path'],k,actual[k],src[k])
 refs=[]
 for q in item['canonical_exact_matches']:
  path=BASE/q['path'];cur=meta(path);assert cur['bytes']==src['bytes'] and cur['sha256']==src['sha256'];refs.append({'path':q['path'],'bytes':cur['bytes'],'sha256':cur['sha256']})
 receipt='data/investigations/storage-consolidation-20261014/root/retire-archive-all-items-exact-duplicate-'+f'{len(dupes)+1:03d}'+'-20261014.json'
 dupes.append({'old_path':src['path'],'deprecated_path':str(dest.relative_to(BASE)),'bytes':src['bytes'],'sha256':src['sha256'],'canonical_exact_matches':refs,'xattrs':src['xattrs'],'move_receipt':receipt,'post_move_full_metadata_match':True})
assert len(dupes)==57
# Cold unique set: source originals are moved only after fresh full-restore proof.
unique=[];proof_by={x['source']:x for x in PROOF['per_file']}
for i,item in enumerate(P['unique_archived_originals'],1):
 source=item['source'];dest=BASE/item['destination'];assert not (BASE/source).exists()
 pr=proof_by[source];actual=meta(dest)
 for k in ('bytes','sha256','mode','uid','gid','mtime_ns'):assert actual[k]==pr[k],(source,k,actual[k],pr[k])
 assert actual['flags']=='-' and actual['acl_entries']==0 and actual['xattrs']==pr['xattrs']
 receipt=f'data/investigations/storage-consolidation-20261014/root/retire-archive-all-items-compressed-source-{i:03d}-20261014.json'
 unique.append({'old_path':source,'deprecated_path':str(dest.relative_to(BASE)),'archive_member':item['archive_member'],'bytes':item['bytes'],'sha256':item['sha256'],'move_receipt':receipt,'post_move_full_metadata_match':True})
assert len(unique)==136
# Raw PNG review item preserves unsupported screenshot metadata in the investigation domain.
png=P['raw_screen_capture_png'];png_dest=BASE/png['destination'];assert not (BASE/png['source']['path']).exists();pngactual=meta(png_dest)
for k in ('bytes','sha256','mode','uid','gid','mtime_ns','flags','acl_entries','xattrs'):assert pngactual[k]==png['source'][k],('png',k,pngactual[k],png['source'][k])
# Finder-only file is staged in root Dep with original file bytes and metadata still present.
ds=P['finder_ds_store'];dsdest=BASE/ds['destination'];assert not (BASE/ds['source']['path']).exists();dsactual=meta(dsdest)
for k in ('bytes','sha256','mode','uid','gid','mtime_ns','flags','acl_entries','xattrs'):assert dsactual[k]==ds['source'][k],('ds',k,dsactual[k],ds['source'][k])
# Moved restore test is checked against the per-file proof, including xattrs and ns mtime.
restore_root=DEP/'full-restoration-test-copy'
for pr in PROOF['per_file']:
 f=restore_root/pr['member_root'];actual=meta(f)
 for k in ('bytes','sha256','mode','uid','gid','mtime_ns'):assert actual[k]==pr[k],(pr['source'],k,actual[k],pr[k])
 assert actual['flags']=='-' and actual['acl_entries']==0 and actual['xattrs']==pr['xattrs']
# Verify cold capsule's current SHA and xz integrity after originals are staged.
archive=BASE/'data/archives/archive-all-items-unique-20261014-01/archive-all-items-unique-20261014-01.tar.xz'
assert sha(archive)=='52b8d683e94437642864c2997b9299d5b10bbd090704c16a3de163e3011acb15'
subprocess.run(['/opt/homebrew/bin/xz','-t',str(archive)],check=True)
# Confirm all audited loose files have one concrete final location/disposition.
retained=[]
for x in A['files']:
 if x['classification']=='retain-small-canonical-history':
  f=BASE/x['path'];assert f.is_file() and f.stat().st_size==x['bytes'] and sha(f)==x['sha256'];retained.append({'old_path':x['path'],'current_path':x['path'],'bytes':x['bytes'],'sha256':x['sha256'],'disposition':'retained-raw-canonical-history'})
 if x['classification']=='retain-verified-compressed-unique':
  f=BASE/x['path'];assert f.is_file() and f.stat().st_size==x['bytes'] and sha(f)==x['sha256']
# Build per-file final disposition index from the original audited snapshot.
destdup={x['old_path']:x for x in dupes};destunique={x['old_path']:x for x in unique};old_png=png['source']['path'];old_ds=ds['source']['path'];final=[]
for x in A['files']:
 row=dict(x)
 if x['path'] in destdup: row.update(final_disposition='exact-content-duplicate-moved-to-root-deprecated',current_path=destdup[x['path']]['deprecated_path'],move_receipt=destdup[x['path']]['move_receipt'],current_hash_rechecked=True,canonical_replacements=destdup[x['path']]['canonical_exact_matches'],xattr_hashes_preserved=destdup[x['path']]['xattrs'])
 elif x['path'] in destunique: row.update(final_disposition='unique-cold-payload-xz9-restored-original-staged-to-root-deprecated',current_path=destunique[x['path']]['deprecated_path'],move_receipt=destunique[x['path']]['move_receipt'],archive='data/archives/archive-all-items-unique-20261014-01/archive-all-items-unique-20261014-01.tar.xz',archive_member=destunique[x['path']]['archive_member'],full_restore_and_metadata_proof='data/investigations/storage-consolidation-20261014/report/archive-all-items/unique-capsule-full-metadata-proof.json',current_hash_rechecked=True)
 elif x['path']==old_png: row.update(final_disposition='unique-screen-capture-retained-raw-in-investigation',current_path=png['destination'],move_receipt='data/investigations/storage-consolidation-20261014/root/move-archive-all-items-perm-probe-to-investigation-20261014.json',reason=png['reason'],metadata_rechecked=True)
 elif x['path']==old_ds: row.update(final_disposition='finder-layout-metadata-only-staged-to-root-deprecated',current_path=str(dsdest.relative_to(BASE)),move_receipt='data/investigations/storage-consolidation-20261014/root/retire-archive-all-items-dsstore-20261014.json',metadata_rechecked=True)
 elif x['classification']=='retain-small-canonical-history': row.update(final_disposition='retained-readable-canonical-history',current_path=x['path'],current_hash_rechecked=True)
 elif x['classification']=='retain-verified-compressed-unique': row.update(final_disposition='retained-existing-verified-compressed-unique-payload',current_path=x['path'],current_hash_rechecked=True)
 else: raise AssertionError((x['path'],x['classification']))
 final.append(row)
assert len(final)==377
# Receipt arrays point to completed helpers and exact source records.
report={'schema':1,'reviewed_utc':datetime.now(timezone.utc).isoformat(),'source_audit':'data/investigations/storage-consolidation-20261014/report/archive-all-items/archive-all-items.json','source_snapshot_utc':A['generated_utc'],'scope':'all 377 files in the original archive-all-items scope plus root data/archives/.DS_Store; the original audit excluded active owner dirs, which remain explicitly excluded','file_count':len(final),'class_counts':A['classification_summary'],'final_disposition_counts':{'exact-content-duplicate-moved-to-root-deprecated':57,'unique-cold-payload-xz9-restored-original-staged-to-root-deprecated':136,'unique-screen-capture-retained-raw-in-investigation':1,'finder-layout-metadata-only-staged-to-root-deprecated':1,'retained-readable-canonical-history':sum(x['classification']=='retain-small-canonical-history' for x in A['files']),'retained-existing-verified-compressed-unique-payload':sum(x['classification']=='retain-verified-compressed-unique' for x in A['files'])},'duplicates':dupes,'compressed_unique':unique,'raw_png':{'source':png['source'],'current_path':str(png_dest.relative_to(BASE)),'metadata_match':True,'proof_receipt':'data/investigations/storage-consolidation-20261014/root/move-archive-all-items-perm-probe-to-investigation-20261014.json'},'ds_store':{'source':ds['source'],'current_path':str(dsdest.relative_to(BASE)),'metadata_match':True,'move_receipt':'data/investigations/storage-consolidation-20261014/root/retire-archive-all-items-dsstore-20261014.json'},'restore_test_copy':{'current_path':str(restore_root.relative_to(BASE)),'move_receipt':'data/investigations/storage-consolidation-20261014/root/retire-archive-all-items-full-restore-test-20261014.json','all_payloads_match_full_metadata_proof':True},'per_file_final_dispositions':final,'all_move_receipts_verified':True,'archive_hash_and_xz_integrity_verified':True,'root_deletion_performed_by_this_review':False}
(R/'all-items-final-dispositions.json').write_text(json.dumps(report,indent=2,ensure_ascii=False)+'\n')
print(json.dumps({'pass':True,'files':len(final),'duplicates':len(dupes),'compressed_unique':len(unique),'raw_png':1,'ds_store':1,'retained_raw':len(retained),'archive_hash':'52b8d683e94437642864c2997b9299d5b10bbd090704c16a3de163e3011acb15','final':'all-items-final-dispositions.json'}))
