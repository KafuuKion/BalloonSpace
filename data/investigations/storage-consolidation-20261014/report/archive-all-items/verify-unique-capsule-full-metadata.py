#!/usr/bin/env python3
"""Recheck old-archive capsule sources and actual restoration before retirement."""
import hashlib, json, os, subprocess
from pathlib import Path
from datetime import datetime, timezone

BASE=Path('~/Documents/Dev/BalloonSpace')
REPORT=BASE/'data/investigations/storage-consolidation-20261014/report/archive-all-items'
AUDIT=json.loads((REPORT/'archive-all-items.json').read_text())
TOPIC=BASE/'data/archives/archive-all-items-unique-20261014-01'
MANIFEST=json.loads((TOPIC/'source-manifest.json').read_text())
RESTORE=BASE/'data/archives/worktree-conservation-20261014/gid0-ownership-template/archive-all-items-review-20261014/archive-all-items-unique-20261014-01'
archive=TOPIC/'archive-all-items-unique-20261014-01.tar.xz'

def sha(path):
 h=hashlib.sha256()
 with open(path,'rb') as f:
  for b in iter(lambda:f.read(1024*1024),b''): h.update(b)
 return h.hexdigest()
def xattrs(path):
 import ctypes
 c=ctypes.CDLL(None,use_errno=True)
 c.listxattr.argtypes=[ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_int];c.listxattr.restype=ctypes.c_ssize_t
 c.getxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];c.getxattr.restype=ctypes.c_ssize_t
 def check(n):
  if n<0: raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()))
  return n
 bpath=os.fsencode(path); n=check(c.listxattr(bpath,None,0,1)); buf=ctypes.create_string_buffer(n)
 got=check(c.listxattr(bpath,buf,n,1)); names=[v.decode() for v in buf.raw[:got].split(b'\0') if v]
 out={}
 for name in names:
  n=check(c.getxattr(bpath,name.encode(),None,0,0,1)); val=ctypes.create_string_buffer(n)
  got=check(c.getxattr(bpath,name.encode(),val,n,0,1)); raw=val.raw[:got]
  out[name]={'bytes':len(raw),'sha256':hashlib.sha256(raw).hexdigest()}
 return out
def flags(path):
 return subprocess.run(['/usr/bin/stat','-f','%Sf',str(path)],capture_output=True,text=True,check=True).stdout.strip()
def acl_lines(path):
 return subprocess.run(['/bin/ls','-lde',str(path)],capture_output=True,text=True,check=True).stdout.splitlines()

expected={x['path']:x for x in AUDIT['files'] if x['classification']=='compress-unique' and x['path']!='data/archives/unified-single-ball/tmp-2026-09-21/scratchpad/perm-probe.png'}
assert len(MANIFEST['items'])==136==len(expected)
rows=[]; total=0; attr_counts={}
for item in MANIFEST['items']:
 source=BASE/item['source']; member=RESTORE/item['member_root']
 assert item['source'] in expected
 source_rows=item['manifest']; assert len(source_rows)==1 and source_rows[0]['path']=='.'
 old=expected[item['source']]; srcrow=source_rows[0]; total+=srcrow['bytes']
 for k,v in [('bytes',srcrow['bytes']),('sha256',srcrow['sha256']),('mode',oct(srcrow['mode'])),('uid',srcrow['uid']),('gid',srcrow['gid']),('mtime_ns',srcrow['mtime_ns'])]:
  assert v==old[k],(item['source'],k,v,old[k])
 for path,row,role in [(source,srcrow,'source'),(member,srcrow,'restore')]:
  s=path.lstat(); assert s.st_size==row['bytes'] and sha(path)==row['sha256']
  assert s.st_uid==row['uid'] and s.st_gid==row['gid'] and (s.st_mode&0o7777)==row['mode']
  assert s.st_mtime_ns==row['mtime_ns'],(role,item['source'],'mtime',s.st_mtime_ns,row['mtime_ns'])
  assert flags(path)=='-'
  assert len(acl_lines(path))==1
  attr=xattrs(path)
  assert set(attr)<= {'com.apple.FinderInfo','com.apple.TextEncoding','com.apple.provenance'}
  if role=='source': source_attrs=attr
  else: assert attr==source_attrs,(item['source'],'xattrs',attr,source_attrs)
 for a in source_attrs: attr_counts[a]=attr_counts.get(a,0)+1
 rows.append({'source':item['source'],'member_root':item['member_root'],'bytes':srcrow['bytes'],'sha256':srcrow['sha256'],'mode':oct(srcrow['mode']),'uid':srcrow['uid'],'gid':srcrow['gid'],'mtime_ns':srcrow['mtime_ns'],'flags':'-', 'acl_entries':0,'xattrs':source_attrs,'source_matches_fresh_manifest':True,'restore_matches_content_mode_owner_mtime_ns_xattrs':True})
# The XZ archive and tar member-set checks are independently repeated against the helper's record.
subprocess.run(['/opt/homebrew/bin/xz','-t',str(archive)],check=True)
with __import__('tarfile').open(archive) as tf:
 names={m.name for m in tf.getmembers()}
 expected_names={i['member_root'] for i in MANIFEST['items']}|{'__CONSOLIDATION_XATTRS__.json'}
 assert names==expected_names,(len(names),len(expected_names))
out={'schema':1,'checked_utc':datetime.now(timezone.utc).isoformat(),'audit_snapshot':'2026-10-14T11:09:31Z','archive':str(archive.relative_to(BASE)),'archive_sha256':sha(archive),'restore_root':str(RESTORE.relative_to(BASE)),'files':len(rows),'logical_bytes':total,'per_file':rows,'all_sources_match_fresh_archive_manifest_and_prior_audit_hash_mode_owner_mtime':True,'full_restore_matches_source_content_mode_uid_gid_mtime_ns_and_xattrs':True,'source_acl_entries':0,'source_flags_nonzero':0,'attribute_counts':attr_counts,'raw_attribute_values_written_to_this_proof':False,'archive_helper_verification':json.loads((TOPIC/'verification.json').read_text())}
(REPORT/'unique-capsule-full-metadata-proof.json').write_text(json.dumps(out,indent=2,ensure_ascii=False)+'\n')
print(json.dumps({'proof':'unique-capsule-full-metadata-proof.json','files':len(rows),'logical_bytes':total,'archive_sha256':out['archive_sha256'],'attribute_counts':attr_counts,'pass':True}))
