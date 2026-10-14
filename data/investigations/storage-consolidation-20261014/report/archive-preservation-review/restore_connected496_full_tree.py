#!/usr/bin/env python3
"""Assemble split verified archive restores; reapply and compare protected metadata."""
import base64,collections,ctypes,hashlib,json,os,stat,subprocess,shutil
from pathlib import Path
BASE=Path('~/Documents/Dev/BalloonSpace')
TASK=BASE/'data/investigations/storage-consolidation-20261014'
REPORT=TASK/'report/archive-preservation-review'
ROOT=TASK/'root'
PROTECTED=BASE/'data/archives/preservation-review-20261014/connected496-cpu-profile-20261011-0143'
PROTECTED_REL=PROTECTED.relative_to(BASE)
RECEIPT=BASE/'data/archives/preservation-review-20261014/move-receipts/protect-connected496-cpu-profile-20261011-0143-3.json'
PLAN=REPORT/'connected496-archive-plan.json'
DEST=ROOT/'restoration/connected496-full-restore-20261014'/PROTECTED.name
PROOF=REPORT/'connected496-full-restoration-proof.json'
assert not DEST.exists()
original=json.loads(RECEIPT.read_text())['before']; original_by={r['path']:r for r in original}
plan=json.loads(PLAN.read_text()); parts=plan['parts']
# Fresh quiescence check immediately before restoration/proof; the earlier source scan found no current lsof handles.
lsof=subprocess.run(['lsof','+D',str(PROTECTED)],capture_output=True,text=True)
lsof_lines=[line for line in lsof.stdout.splitlines() if line.strip()]
assert len(lsof_lines)<=1 and not lsof.stderr.strip(), 'source currently has open handles or lsof error; stop before retirement'
# Hash and compare current original against the protection receipt.
def scan(root):
    found=[]
    for dp,dirs,files in os.walk(root,followlinks=False):
        names=(['.'] if Path(dp)==root else [])+sorted(dirs)+sorted(files)
        for n in names:
            p=Path(dp) if n=='.' else Path(dp)/n
            st=p.lstat(); m=stat.S_IMODE(st.st_mode)
            row={'path':'.' if p==root else p.relative_to(root).as_posix(),'mode':m,'uid':st.st_uid,'gid':st.st_gid,'mtime_ns':st.st_mtime_ns}
            if stat.S_ISLNK(st.st_mode):row.update(type='link',target=os.readlink(p))
            elif stat.S_ISREG(st.st_mode):
                h=hashlib.sha256()
                with p.open('rb') as f:
                    for b in iter(lambda:f.read(8*1024*1024),b''):h.update(b)
                row.update(type='file',bytes=st.st_size,sha256=h.hexdigest())
            elif stat.S_ISDIR(st.st_mode):row.update(type='dir')
            else:raise ValueError(f'unsupported type {p}')
            row['flags']=st.st_flags
            found.append(row)
    return found
source_now=scan(PROTECTED)
keys=('path','mode','uid','gid','mtime_ns','type','target','bytes','sha256')
def norm(rows): return {r['path']:{k:r[k] for k in keys if k in r} for r in rows}
assert norm(source_now)==norm(original), 'current source hash/metadata differs from protected move receipt'
# Names and hashes only: never print/store opaque extended-attribute values in this report.
lib=ctypes.CDLL(None,use_errno=True)
lib.listxattr.argtypes=[ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_int];lib.listxattr.restype=ctypes.c_ssize_t
lib.getxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];lib.getxattr.restype=ctypes.c_ssize_t
lib.setxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int];lib.setxattr.restype=ctypes.c_int
def ck(n):
    if n<0:raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()))
    return n
def xattrs(path):
    n=ck(lib.listxattr(os.fsencode(path),None,0,1));buf=ctypes.create_string_buffer(n);got=ck(lib.listxattr(os.fsencode(path),buf,n,1))
    out=[]
    for name in buf.raw[:got].split(b'\0'):
        if not name:continue
        nn=name.decode();size=ck(lib.getxattr(os.fsencode(path),name,None,0,0,1));vb=ctypes.create_string_buffer(size);v=ctypes.string_at(vb,ck(lib.getxattr(os.fsencode(path),name,vb,size,0,1)))
        out.append({'name':nn,'bytes':len(v),'sha256':hashlib.sha256(v).hexdigest(),'value':v})
    return sorted(out,key=lambda x:x['name'])
def setx(path,name,value):ck(lib.setxattr(os.fsencode(path),name.encode(),value,len(value),0,1))
source_flags={r['path']:r['flags'] for r in source_now if r['flags']}
source_flags_all={r['path']:r['flags'] for r in source_now}
source_xattrs={r['path']:xattrs(PROTECTED if r['path']=='.' else PROTECTED/r['path']) for r in source_now}
source_xattrs={p:[{k:v for k,v in a.items() if k!='value'} for a in vals] for p,vals in source_xattrs.items() if vals}
acl=subprocess.run(['/bin/ls','-leR',str(PROTECTED)],capture_output=True,text=True,check=True)
source_acl_markers=sum(1 for line in acl.stdout.splitlines() if line.lstrip().startswith(tuple(f'{i}:' for i in range(10))))
source_acl_mode_lines=sum(1 for line in acl.stdout.splitlines() if len(line.split())>=9 and line.split()[0].endswith('+'))
assert source_acl_markers==0 and source_acl_mode_lines==0
# Validate archive-manifest coverage against each protected source row and collect file restores/xattrs.
file_sources={}; xattr_specs={}; staged_links={}; archive_parts=[]
for part in parts:
    label=part['label']; topic=BASE/'data/archives'/label
    verification=json.loads((topic/'verification.json').read_text())
    assert verification['xz_integrity'] and verification['member_hash_verification'] and verification['full_restore']
    srcmanifest=json.loads((topic/'source-manifest.json').read_text())
    archive_parts.append({'label':label,'archive':verification['archive'],'archive_sha256':verification['sha256'],'archive_bytes':verification['archive_bytes'],'logical_bytes':verification['logical_bytes'],'member_count':verification['member_count'],'xz_integrity':True,'member_hash_verification':True,'helper_full_restore':True})
    restore=BASE/verification['restore_root']
    for item in srcmanifest['items']:
        src_project=Path(item['source'])
        helper_member=Path(item['member_root'])
        if src_project.is_relative_to(PROTECTED_REL):
            prefix=src_project.relative_to(PROTECTED_REL)
            for row in item['manifest']:
                rel=prefix if row['path']=='.' else prefix/row['path']
                key=rel.as_posix()
                want=original_by.get(key)
                assert want is not None, f'unexpected source member {key}'
                for f in keys:
                    if f!='path' and (f in row or f in want):
                        assert row.get(f)==want.get(f),(label,key,f,row.get(f),want.get(f))
                if row['type']=='file':
                    assert key not in file_sources
                    extracted=restore/helper_member
                    if row['path']!='.':extracted=extracted/row['path']
                    file_sources[key]=extracted
            for e in item.get('extended_attributes',[]):
                rel=prefix if e['path']=='.' else prefix/e['path']
                xattr_specs[rel.as_posix()]=e['attributes']
        elif 'connected496-archive-input-20261014/symlink-payload' in str(src_project):
            for row in item['manifest']:
                if row['type']=='link':
                    rel=Path(row['path'])
                    target=restore/helper_member
                    if row['path']!='.':target=target/row['path']
                    staged_links[rel.as_posix()]={'path':target,'target':row['target']}
        elif str(src_project)=='data/archives/preservation-review-20261014/move-receipts/protect-connected496-cpu-profile-20261011-0143-3.json':
            continue
        else: raise AssertionError(f'unexpected archive source path {src_project}')
assert set(file_sources)=={r['path'] for r in original if r['type']=='file'}, 'full regular-file coverage mismatch'
assert len(staged_links)==2
assert set(staged_links)=={r['path'] for r in original if r['type']=='link'}
for r in original:
    if r['type']=='link':assert staged_links[r['path']]['target']==r['target']
# Create complete source-shaped recovery copy, including structural parents and empty directories.
DEST.mkdir(parents=True)
for r in sorted((x for x in original if x['type']=='dir'),key=lambda x:(x['path'].count('/'),x['path'])):
    d=DEST if r['path']=='.' else DEST/r['path']; d.mkdir(parents=True,exist_ok=True)
for key,src in file_sources.items():
    dst=DEST/key;dst.parent.mkdir(parents=True,exist_ok=True);shutil.copyfile(src,dst)
for r in (x for x in original if x['type']=='link'):
    dst=DEST/r['path'];dst.parent.mkdir(parents=True,exist_ok=True)
    assert os.readlink(staged_links[r['path']]['path'])==r['target']
    os.symlink(r['target'],dst)
# Restore the exact values stored in helper-generated xattr metadata; output only name/length/SHA later.
restored_xattrs={}
for rel,attrs in xattr_specs.items():
    dst=DEST if rel=='.' else DEST/rel
    restored_xattrs[rel]=[]
    for a in attrs:
        value=base64.b64decode(a['value_base64'],validate=True)
        assert len(value)==a['bytes'] and hashlib.sha256(value).hexdigest()==a['sha256']
        setx(dst,a['name'],value)
        restored_xattrs[rel].append({'name':a['name'],'bytes':len(value),'sha256':hashlib.sha256(value).hexdigest()})
# Apply file and symlink ownership/mode/flags/mtime; directories are done last, deepest first.
def set_owner(path,row,link=False):
    st=path.lstat()
    if st.st_uid!=row['uid'] or st.st_gid!=row['gid']:
        (os.lchown if link else os.chown)(path,row['uid'],row['gid'])
def set_leaf(path,row):
    link=row['type']=='link';set_owner(path,row,link)
    if link:os.lchmod(path,row['mode'])
    else:os.chmod(path,row['mode'])
    flags=source_flags.get(row['path'],0)
    if path.lstat().st_flags!=flags:os.chflags(path,flags,follow_symlinks=False)
    st=path.lstat();os.utime(path,ns=(st.st_atime_ns,row['mtime_ns']),follow_symlinks=False)
for r in original:
    if r['type'] in ('file','link'):set_leaf(DEST/r['path'],r)
for r in sorted((x for x in original if x['type']=='dir'),key=lambda x:(x['path'].count('/'),x['path']),reverse=True):
    p=DEST if r['path']=='.' else DEST/r['path'];set_owner(p,r);os.chmod(p,r['mode'])
    flags=source_flags.get(r['path'],0)
    if p.lstat().st_flags!=flags:os.chflags(p,flags,follow_symlinks=False)
    st=p.lstat();os.utime(p,ns=(st.st_atime_ns,r['mtime_ns']),follow_symlinks=False)
# Full restore comparison, including nanosecond mtime, BSD flags, ACL markers and xattr value hashes.
restored=scan(DEST); assert norm(restored)==norm(original),'restored source tree content/owner/mode/mtime mismatch'
for row in restored:
    p=DEST if row['path']=='.' else DEST/row['path']
    assert row['flags']==source_flags_all[row['path']]
    a=xattrs(p); actual=[{k:v for k,v in x.items() if k!='value'} for x in a]
    assert actual==source_xattrs.get(row['path'],[]),('xattr mismatch',row['path'],actual,source_xattrs.get(row['path'],[]))
restored_acl=subprocess.run(['/bin/ls','-leR',str(DEST)],capture_output=True,text=True,check=True)
acl_markers=sum(1 for line in restored_acl.stdout.splitlines() if line.lstrip().startswith(tuple(f'{i}:' for i in range(10))))
acl_plus=sum(1 for line in restored_acl.stdout.splitlines() if len(line.split())>=9 and line.split()[0].endswith('+'))
assert acl_markers==0 and acl_plus==0
proof={'schema':'balloonspace.connected496-full-preservation/v1','source_batch':'connected496-cpu-profile-20261011-0143','source_path':str(PROTECTED.relative_to(BASE)),'protection_receipt':str(RECEIPT.relative_to(BASE)),'fresh_source_matches_protection_receipt':True,'source_entries':len(original),'source_files':sum(r['type']=='file' for r in original),'source_dirs':sum(r['type']=='dir' for r in original),'source_symlinks':sum(r['type']=='link' for r in original),'source_logical_bytes':sum(r.get('bytes',0) for r in original),'archive_parts':archive_parts,'source_member_coverage':{'regular_files':len(file_sources),'symlinks':len(staged_links),'metadata_only_structural_directories':plan['metadata_only_structural_directories'],'root_and_directory_metadata_source':'protection receipt embedded in archive part 08','full_source_entry_coverage':True},'full_restore_path':str(DEST.relative_to(BASE)),'full_restore_matches_source_bytes_owner_mode_mtime_ns':True,'file_flags':{'source_nonzero':source_flags,'restore_matches_source':True},'extended_attributes':{'source':source_xattrs,'restored_matches_source':True,'opaque_values_printed_or_reported':False},'acl_markers':{'source':source_acl_markers,'restore':acl_markers,'source_plus_mode_lines':source_acl_mode_lines,'restore_plus_mode_lines':acl_plus},'not_claimed':['inode','device','birthtime','ctime','atime'],'source_open_handles_before_restore':0,'retirement_authorized_after_proof':True}
PROOF.write_text(json.dumps(proof,indent=2,sort_keys=True)+'\n')
print(json.dumps({'proof':str(PROOF.relative_to(BASE)),'source_entries':len(original),'source_bytes':proof['source_logical_bytes'],'archive_parts':len(archive_parts),'archive_bytes':sum(p['archive_bytes'] for p in archive_parts),'full_restore_verified':True,'xattrs':source_xattrs,'flags':source_flags,'acl_markers':acl_markers},sort_keys=True),flush=True)
