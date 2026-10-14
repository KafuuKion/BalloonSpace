#!/usr/bin/env python3
"""Preserve selected cold inputs using xz -9; full member/hash/restore test before disposal."""
from pathlib import Path
import sys,os,json,time,tarfile,subprocess,hashlib,stat,base64,io,ctypes,re,ast
if any(x in {'--help','-h'} for x in sys.argv[1:]):
 print('Usage: archive_verified.py <unique-label> <project-source>... [--project-relative] [--preserve-known-xattrs] [--allow-reviewed-macl] [--allow-reviewed-provenance] [--min-free-gib=5.5]')
 print('Caller must verify zero ACL/unsupported flags, source quiescence, reviewed metadata and exact restoration before original retirement. No source is moved or deleted.')
 raise SystemExit(0)
if len(sys.argv)<3 or not re.fullmatch(r'[a-z0-9][a-z0-9-]*',sys.argv[1]):
 raise SystemExit('A unique lowercase label and at least one project source are required; no output created.')
for arg in sys.argv[2:]:
 if arg.startswith('--') and arg not in {'--project-relative','--preserve-known-xattrs','--allow-reviewed-macl','--allow-reviewed-provenance'} and not arg.startswith('--min-free-gib='):
  raise SystemExit('Unrecognized option; no output created: '+arg)
from migrate import manifest,digest
libc=ctypes.CDLL(None,use_errno=True)
libc.listxattr.argtypes=[ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_int];libc.listxattr.restype=ctypes.c_ssize_t
libc.getxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];libc.getxattr.restype=ctypes.c_ssize_t
libc.setxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];libc.setxattr.restype=ctypes.c_int
def xattr_result(n):
 if n<0:raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()))
 return n
def list_xattrs(path):
 size=xattr_result(libc.listxattr(os.fsencode(path),None,0,1));buf=ctypes.create_string_buffer(size)
 got=xattr_result(libc.listxattr(os.fsencode(path),buf,size,1));return [x.decode('utf-8') for x in buf.raw[:got].split(b'\0') if x]
def get_xattr(path,name):
 size=xattr_result(libc.getxattr(os.fsencode(path),name.encode(),None,0,0,1));buf=ctypes.create_string_buffer(size)
 got=xattr_result(libc.getxattr(os.fsencode(path),name.encode(),buf,size,0,1));return buf.raw[:got]
def set_xattr(path,name,value):
 xattr_result(libc.setxattr(os.fsencode(path),name.encode(),value,len(value),0,1))
BASE=Path('~/Documents/Dev/BalloonSpace');REPORT=BASE/'data/investigations/storage-consolidation-20261014/root'
label=sys.argv[1]; relative_members='--project-relative' in sys.argv[2:]
preserve_xattrs='--preserve-known-xattrs' in sys.argv[2:]
allow_macl='--allow-reviewed-macl' in sys.argv[2:]
if allow_macl:
 proof=json.loads((BASE/'data/investigations/storage-consolidation-20261014/prevention/macl-roundtrip/proof.json').read_text())
 assert proof['byte_exact_roundtrip'] and proof['source_unchanged'],'Reviewed opaque metadata restoration proof required'
allowed_xattrs={'com.apple.FinderInfo','com.apple.TextEncoding'}|({'com.apple.macl'} if allow_macl else set())
if '--allow-reviewed-provenance' in sys.argv[2:]:
 proof=json.loads((BASE/'data/investigations/storage-consolidation-20261014/prevention/provenance-roundtrip/proof.json').read_text())
 assert proof['byte_exact_roundtrip'] and proof['source_unchanged'],'Reviewed opaque provenance restoration proof required'
 allowed_xattrs.add('com.apple.provenance')
floor_args=[x for x in sys.argv[2:] if x.startswith('--min-free-gib=')]
assert len(floor_args)<=1
min_free_gib=float(floor_args[0].split('=',1)[1]) if floor_args else 10
assert min_free_gib>=5.5,'Include the reserved512MiB native-task budget above temporary5GiB floor'
if min_free_gib<10:
 auth=json.loads((BASE/'data/investigations/storage-consolidation-20261014/root/user-release-space-approval-20261014.json').read_text())
 assert auth['temporary_free_space_floor_bytes']==5*1024**3
sources=[Path(x).resolve() for x in sys.argv[2:] if x not in {'--project-relative','--preserve-known-xattrs','--allow-reviewed-macl','--allow-reviewed-provenance'} and not x.startswith('--min-free-gib=')]
assert sources,'At least one source required; no output created'
assert all(p.is_relative_to(BASE) and p.exists() for p in sources),'All sources must exist within the project; no output created'
member_names={p:str(p.relative_to(BASE)) if relative_members else p.name for p in sources}
assert len(set(member_names.values()))==len(sources),'archive names collision'
a=BASE/'data/archives'/label;a.mkdir(parents=True,exist_ok=False)
archive=a/(label+'.tar.xz');restore=REPORT/'restoration'/label;restore.mkdir(parents=True,exist_ok=False)
items=[]
for p in sources:
 assert p.is_relative_to(BASE) and p.exists()
 item={'source':str(p.relative_to(BASE)),'member_root':member_names[p],'manifest':manifest(p)}
 if preserve_xattrs:
  attrs=[]
  for row in item['manifest']:
   f=p if row['path']=='.' else p/row['path'];values=[]
   for name in list_xattrs(f):
    assert name in allowed_xattrs,'Unreviewed extended attribute name; original retained'
    value=get_xattr(f,name)
    values.append({'name':name,'bytes':len(value),'sha256':hashlib.sha256(value).hexdigest(),'value_base64':base64.b64encode(value).decode('ascii')})
   if values:attrs.append({'path':row['path'],'attributes':values})
  item['extended_attributes']=attrs
 items.append(item)
logical=sum(r.get('bytes',0) for x in items for r in x['manifest'])
assert os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize-logical*2>min_free_gib*1024**3,'reserve'
(a/'source-manifest.json').write_text(json.dumps({'schema':1,'items':items},indent=2)+'\n')
xattr_data=json.dumps({'schema':1,'items':[{'member_root':x['member_root'],'extended_attributes':x.get('extended_attributes',[])} for x in items]},indent=2).encode() if preserve_xattrs else None
with archive.open('xb') as outf:
 proc=subprocess.Popen(['/opt/homebrew/bin/xz','-9','-c','-T1'],stdin=subprocess.PIPE,stdout=outf)
 with tarfile.open(fileobj=proc.stdin,mode='w|',format=tarfile.PAX_FORMAT) as t:
  for p in sources:t.add(p,arcname=member_names[p],recursive=True)
  if xattr_data is not None:
   info=tarfile.TarInfo('__CONSOLIDATION_XATTRS__.json');info.mode=0o644;info.size=len(xattr_data);info.mtime=int(time.time());t.addfile(info,io.BytesIO(xattr_data))
 proc.stdin.close();assert proc.wait()==0
subprocess.run(['/opt/homebrew/bin/xz','-t',str(archive)],check=True)
with tarfile.open(archive) as t:
 members=t.getmembers(); expected={x['member_root']+('/'+r['path'] if r['path']!='.' else ''):r for x in items for r in x['manifest']}
 actual={m.name for m in members};extra={'__CONSOLIDATION_XATTRS__.json'} if xattr_data is not None else set();assert actual==set(expected)|extra,(actual^(set(expected)|extra))
 for m in members:
  if m.name in extra:
   assert t.extractfile(m).read()==xattr_data;continue
  r=expected[m.name];assert m.mode==r['mode']
  if r['type']=='file':assert m.isfile() and m.size==r['bytes'] and hashlib.sha256(t.extractfile(m).read()).hexdigest()==r['sha256']
  elif r['type']=='link':assert m.issym() and m.linkname==r['target']
  elif r['type']=='fifo':assert m.isfifo(),'FIFO metadata member must be conserved without opening the pipe'
  else:assert m.isdir()
 t.extractall(restore,filter='fully_trusted')
if preserve_xattrs:
 restored_metadata=json.loads((restore/'__CONSOLIDATION_XATTRS__.json').read_text())
 for x in restored_metadata['items']:
  for entry in x['extended_attributes']:
   f=restore/x['member_root'];f=f if entry['path']=='.' else f/entry['path']
   for attribute in entry['attributes']:
    value=base64.b64decode(attribute['value_base64'],validate=True);assert hashlib.sha256(value).hexdigest()==attribute['sha256']
    set_xattr(f,attribute['name'],value)
    assert get_xattr(f,attribute['name'])==value
for x in items:
 post=manifest(restore/x['member_root']);before=x['manifest']
 keys=['path','mode','uid','gid','type','target','bytes','sha256']
 assert [{k:r[k] for k in keys if k in r} for r in post]==[{k:r[k] for k in keys if k in r} for r in before],'restore mismatch'
receipt={'schema':1,'label':label,'archive':str(archive.relative_to(BASE)),'sha256':digest(archive),'archive_bytes':archive.stat().st_size,'logical_bytes':logical,'member_count':len(members),'members':sorted(actual),'xz_integrity':True,'member_hash_verification':True,'full_restore':True,'restore_root':str(restore.relative_to(BASE)),'time':time.time()}
receipt.update(extended_attributes_preserved=preserve_xattrs,extended_attribute_count=sum(len(e['attributes']) for x in items for e in x.get('extended_attributes',[])),extended_attribute_recovery_member='__CONSOLIDATION_XATTRS__.json' if preserve_xattrs else None,reviewed_attribute_names=sorted(allowed_xattrs),temporary_free_space_guard_gib=min_free_gib)
(a/'verification.json').write_text(json.dumps(receipt,indent=2)+'\n')
(a/'SHA256SUMS').write_text(receipt['sha256']+'  '+archive.name+'\n')
(a/'README.md').write_text('# '+label+'\n\nVerified xz -9 cold preservation. Original data may be deleted only after this archive, source-manifest.json and verification.json are preserved. Full inventory and per-file hashes verified, then extracted into a fresh directory and checked byte-for-byte with modes and owners.\n\nRestore into a new empty directory with `tar -xJpf '+archive.name+' -C <empty-directory>`. Check all paths/types/modes and SHA-256 against source-manifest.json. Never extract over the live project or execute archived binaries during verification.\n\nSource paths in the manifest describe provenance before consolidation, not current invocation locations. Recovery limitations: file contents, links, mode, uid/gid and inventory checked; ACLs/extended attributes are not promised by this Python archive.\n')
if preserve_xattrs:
 readme=a/'README.md';readme.write_text(readme.read_text().replace('ACLs/extended attributes are not promised by this Python archive.','ACLs are not stored; the caller must confirm zero source ACLs. Reviewed FinderInfo/TextEncoding attributes are stored in the archive metadata member and restored with the companion script.'))
 restore_code="""#!/usr/bin/env python3
\"\"\"Restore reviewed nonsecret extended attributes after extracting into an empty directory.\"\"\"
import sys,json,base64,hashlib,os,ctypes
from pathlib import Path
libc=ctypes.CDLL(None,use_errno=True)
libc.getxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];libc.getxattr.restype=ctypes.c_ssize_t
libc.setxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];libc.setxattr.restype=ctypes.c_int
def check(n):
 if n<0:raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()))
 return n
def get(path,name):
 size=check(libc.getxattr(os.fsencode(path),name.encode(),None,0,0,1));buf=ctypes.create_string_buffer(size)
 got=check(libc.getxattr(os.fsencode(path),name.encode(),buf,size,0,1));return buf.raw[:got]
root=Path(sys.argv[1]).resolve()
data=json.loads((root/'__CONSOLIDATION_XATTRS__.json').read_text())
for item in data['items']:
 for entry in item['extended_attributes']:
  path=root/item['member_root'];path=path if entry['path']=='.' else path/entry['path']
  assert path.is_relative_to(root) and '..' not in path.parts
  for a in entry['attributes']:
    assert a['name'] in {'com.apple.FinderInfo','com.apple.TextEncoding','com.apple.macl','com.apple.provenance'}
    value=base64.b64decode(a['value_base64'],validate=True)
    assert hashlib.sha256(value).hexdigest()==a['sha256'] and len(value)==a['bytes']
    check(libc.setxattr(os.fsencode(path),a['name'].encode(),value,len(value),0,1))
    assert get(path,a['name'])==value
print('Extended attributes restored and verified.')
"""
 ast.parse(restore_code,filename='restore_xattrs.py')
 (a/'restore_xattrs.py').write_text(restore_code)
 with (a/'README.md').open('a') as f:f.write('\nReviewed extended attribute names: '+', '.join(sorted(allowed_xattrs))+'. Values are preserved in the archive metadata member and source manifest. After extraction run `python3 restore_xattrs.py <empty-directory>`; the actual restoration test applied and verified every value. No ACL preservation claim: the caller must verify zero source ACL entries before original retirement.\n')
# User-facing standalone recovery must account for macOS unprivileged tar group
# inheritance; the internal Python restoration test does not establish that CLI.
ownership_template=BASE/'data/investigations/storage-consolidation-20261014/report/standalone-restore-acceptance/ownership-template.py'
ownership_code=ownership_template.read_text().replace('__MANIFEST_SHA256__',digest(a/'source-manifest.json'))
ast.parse(ownership_code,filename='restore_ownership.py')
(a/'restore_ownership.py').write_text(ownership_code)
source_gids={row['gid'] for item in items for row in item['manifest']}
if 0 in source_gids:
 preparation='This packet includes source group 0. Use an absolute NEW child path beneath the durable data/archives/worktree-conservation-20261014/gid0-ownership-template parent (UID 504/GID 0). Preparation requires group-0 parent inheritance; the companion rejects any source group-0 node restored with another group and legally changes only source group-20 nodes to staff. No sudo or source metadata normalization is performed.'
else:
 preparation='Run as original source owner UID 504. Use an absolute NEW child path beneath a parent owned by that user. Preparation creates the empty destination with GID 20 (staff), matching this packet source group; it refuses an existing destination.'
commands='shasum -a 256 -c SHA256SUMS\nxz -t '+archive.name+'\npython3 restore_ownership.py --prepare <empty-directory>\ntar -xJpf '+archive.name+' -C <empty-directory>\n'
if preserve_xattrs:commands+='python3 restore_xattrs.py <empty-directory>\n'
commands+='python3 restore_ownership.py <empty-directory>\n'
current_recipe='## Current standalone recovery recipe — 2026-10-14\n\nThe following supersedes the earlier generic extraction-only invocation. A successful tar exit does not establish UID/GID conservation on macOS. '+preparation+'\n\nFrom this packet directory:\n\n```bash\n'+commands+'```\n\nThe ownership companion pins the immutable source manifest, checks the complete declared path/type/literal-link inventory without following symbolic links, then applies and verifies source UID/GID, mode and exact nanosecond mtime. Check all file-body hashes against source-manifest.json afterward. External symbolic-link target availability, ACLs, undocumented source flags and birth times are outside this packet conservation scope. Never execute restored products during verification. The internal archive verification receipt remains bounded to the checks it actually ran.\n\n## Earlier recipe and provenance — superseded for invocation\n\n'
readme=a/'README.md';prior=readme.read_text();header='# '+label+'\n\n'
assert prior.startswith(header)
readme.write_text(header+current_recipe+prior[len(header):])
print(json.dumps({k:v for k,v in receipt.items() if k!='members'}),flush=True)
