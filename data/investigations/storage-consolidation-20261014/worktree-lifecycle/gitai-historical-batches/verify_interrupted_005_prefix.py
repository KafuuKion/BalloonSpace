#!/usr/bin/env python3
"""Prove interrupted xz/tar payload bytes are a subset/prefix of sealed batch005."""
import gzip,hashlib,io,json,lzma,os,tarfile,datetime
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/gitai-historical-batches'
OLD=OUT/'attempts/historical-remainder-005-interrupted-20261014'
PACKET=ROOT/'data/archives/gitai-current-preservation-20261014/historical-remainder-005'
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
oldsha=sha(OLD/'values.tar.xz')
if oldsha!='a6c4337c4f327bebd8ffb53af15c96c5539b90f0b5b1bc9475e710baa71aa98b':raise RuntimeError('Interrupted carrier changed')
manifestbytes=(PACKET/'manifest.json').read_bytes();m=json.loads(manifestbytes)
if sha(PACKET/'values.tar.xz')!=m['archive_sha256']:raise RuntimeError('Sealed005carrier changed')
entries=m['core']['source_entries'];allowed_dirs={'payload/'+p for p,r in entries.items() if r['metadata']['type']=='directory'}|{'payload/'+p for p in m['core']['scaffold_directories']}
class PrefixReader:
 def __init__(self,p):self.f=p.open('rb');self.d=lzma.LZMADecompressor();self.total=0;self.input_eof=False
 def read(self,n):
  out=bytearray()
  while len(out)<n:
   if self.d.eof:break
   if self.d.needs_input:
    data=self.f.read(65536)
    if not data:self.input_eof=True;break
   else:data=b''
   b=self.d.decompress(data,max_length=n-len(out));out.extend(b)
   self.total+=len(b)
   if self.total>650*1024**2:raise RuntimeError('Interrupted decompression budget exceeded')
  return bytes(out)
reader=PrefixReader(OLD/'values.tar.xz');rows={};seen=set();truncated=False;dirs=0
try:
 with tarfile.open(fileobj=reader,mode='r|') as t:
  for member in t:
   name=member.name.rstrip('/')
   if name in seen or member.linkname or set(member.pax_headers)-{'path'}:raise RuntimeError('Unexpected partial tar structure')
   seen.add(name)
   if member.isdir():
    if name not in allowed_dirs or member.size:raise RuntimeError('Unexpected partial directory')
    dirs+=1;continue
   if not member.isfile() or not name.startswith('payload/'):raise RuntimeError('Unexpected partial payload role')
   rel=name[len('payload/'):];row=entries[rel]
   if row['metadata']['type']!='regular_file' or member.size!=row['bytes']:raise RuntimeError('Partial member differs from complete manifest')
   h=hashlib.sha256();n=0;stream=t.extractfile(member)
   try:
    for b in iter(lambda:stream.read(65536),b''):h.update(b);n+=len(b)
   except (tarfile.ReadError,EOFError):truncated=True
   if n==row['bytes'] and h.hexdigest()!=row['sha256']:raise RuntimeError('Complete partial member differs from conserved value')
   rows[name]={'bytes':n,'declared_bytes':row['bytes'],'sha256':h.hexdigest(),'complete':n==row['bytes']}
   if truncated:break
except (tarfile.ReadError,EOFError):truncated=True
finally:reader.f.close()
if not truncated or reader.d.eof:raise RuntimeError('Expected interrupted xz prefix, not a complete carrier')
# Only the final truncated member can lack a complete-value SHA; compare its
# observed prefix against the independently restored/verified complete carrier.
pending={name:r for name,r in rows.items() if not r['complete']}
with tarfile.open(PACKET/'values.tar.xz',mode='r|xz') as t:
 for member in t:
  if member.name in pending:
   r=pending.pop(member.name);s=t.extractfile(member);h=hashlib.sha256();left=r['bytes']
   while left:
    b=s.read(min(65536,left))
    if not b:raise RuntimeError('Complete carrier prefix absent')
    h.update(b);left-=len(b)
   if h.hexdigest()!=r['sha256']:raise RuntimeError('Interrupted last payload prefix differs')
  if not pending:break
if pending:raise RuntimeError('Interrupted payload absent from verified carrier')
pre=json.loads(gzip.decompress((OLD/'metadata-before-bodies.json.gz').read_bytes()))
if set(pre['source_entries'])!=set(entries):raise RuntimeError('Pre-body metadata source pathset differs')
def norm(row):return {k:v for k,v in row['metadata'].items() if k!='atime_ns'}
if any(norm(r)!=norm(entries[p]) for p,r in pre['source_entries'].items()):raise RuntimeError('Source metadata drift beyond read atime')
result={'schema':1,'pass':True,'utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'interrupted_carrier_sha256':oldsha,'interrupted_carrier_bytes':(OLD/'values.tar.xz').stat().st_size,'complete_carrier_sha256':m['archive_sha256'],'manifest_sha256':hashlib.sha256(manifestbytes).hexdigest(),'partial_member_count':len(rows),'partial_directory_count':dirs,'complete_partial_file_count':sum(r['complete'] for r in rows.values()),'partial_body_bytes_verified':sum(r['bytes'] for r in rows.values()),'all_complete_members_full_sha_equal':True,'any_last_incomplete_body_prefix_equal':True,'all_pre_body_source_metadata_equal_except_volatile_atime':True,'source_payloads_read':False,'opaque_bodies_decoded_or_printed':False,'unique_earlier_pre_body_metadata_retained':str((OLD/'metadata-before-bodies.json.gz').relative_to(ROOT)),'partial_payload_reproducible_from_complete_conserved_values':True,'members':rows}
p=OUT/'interrupted-005-payload-subset-proof.json'
with p.open('x') as f:json.dump(result,f,indent=2);f.write('\n');f.flush();os.fsync(f.fileno())
print(json.dumps({k:result[k] for k in ('pass','partial_member_count','complete_partial_file_count','partial_body_bytes_verified')}))
