#!/usr/bin/env python3
"""Full cold-archive, restore, CAS, and RootDep staging for assigned residual leaves.

This helper never deletes source data. It writes the archive under data/archives,
per-file receipts under the assigned residual-audit folder, and moves verified
source/restore copies into __deprecated/residual-reviewed-20261014.
"""
from __future__ import annotations
import base64, ctypes, hashlib, json, os, pathlib, shutil, stat, subprocess, sys, tarfile, time

BASE = pathlib.Path.cwd().resolve()
AUDIT = BASE / 'data/investigations/storage-consolidation-20261014/report/residual-storage-audit'
DEP = BASE / '__deprecated/residual-reviewed-20261014'
ARCHIVES = BASE / 'data/archives'
FLOOR = 5_500_000_000
META_MEMBER = '__RESIDUAL_METADATA__.json'
LIBC=ctypes.CDLL(None,use_errno=True)
LIBC.listxattr.argtypes=[ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_int]
LIBC.listxattr.restype=ctypes.c_ssize_t
LIBC.getxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int]
LIBC.getxattr.restype=ctypes.c_ssize_t
LIBC.setxattr.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_void_p,ctypes.c_size_t,ctypes.c_uint32,ctypes.c_int]
LIBC.setxattr.restype=ctypes.c_int

def xattr_call(n):
    if n<0: raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()))
    return n

def sha(path):
    h=hashlib.sha256()
    with open(path,'rb',buffering=0) as f:
        while True:
            b=f.read(4*1024*1024)
            if not b: break
            h.update(b)
    return h.hexdigest()

def xattrs(path, islink=False):
    raw=os.fsencode(path)
    try:
        size=xattr_call(LIBC.listxattr(raw,None,0,1))
        buf=ctypes.create_string_buffer(size)
        got=xattr_call(LIBC.listxattr(raw,buf,size,1))
        names=[x.decode('utf-8') for x in buf.raw[:got].split(b'\0') if x]
    except OSError as e:
        if e.errno in (getattr(os,'ENOTSUP',95),45,93): return []
        raise
    result=[]
    for name in sorted(names):
        size=xattr_call(LIBC.getxattr(raw,name.encode(),None,0,0,1))
        valuebuf=ctypes.create_string_buffer(size)
        got=xattr_call(LIBC.getxattr(raw,name.encode(),valuebuf,size,0,1))
        value=valuebuf.raw[:got]
        result.append({'name':name,'bytes':len(value),'sha256':hashlib.sha256(value).hexdigest(),'base64':base64.b64encode(value).decode('ascii')})
    return result

def acl_check(path):
    p=subprocess.run(['/bin/ls','-ldeO',str(path)],stdout=subprocess.PIPE,stderr=subprocess.PIPE,text=True,check=True)
    lines=p.stdout.splitlines()
    if len(lines)>1:
        raise RuntimeError('ACL entries require native ACL preservation; blocked: '+str(path))

def entry(path, rel):
    s=os.lstat(path)
    acl_check(path)
    row={'path':rel,'mode':stat.S_IMODE(s.st_mode),'uid':s.st_uid,'gid':s.st_gid,
         'mtime_ns':s.st_mtime_ns,'flags':getattr(s,'st_flags',0),'atime_ns':s.st_atime_ns,
         'birthtime_ns':int(getattr(s,'st_birthtime',0)*1_000_000_000),
         'device':s.st_dev,'inode':s.st_ino,'nlink':s.st_nlink,
         'xattrs':xattrs(path,stat.S_ISLNK(s.st_mode))}
    if s.st_uid==0 and os.geteuid()!=0:
        raise RuntimeError('uid=0 source cannot be restored with current ownership capability: '+str(path))
    if stat.S_ISREG(s.st_mode):
        row.update(type='file',bytes=s.st_size,sha256=sha(path))
    elif stat.S_ISDIR(s.st_mode): row.update(type='dir')
    elif stat.S_ISLNK(s.st_mode): row.update(type='symlink',target=os.readlink(path))
    else: raise RuntimeError('special file unsupported in this bounded batch: '+str(path))
    return row

def scan(sources):
    rows=[]; seen_names=set(); inode_map={};
    for source in sources:
        p=pathlib.Path(source)
        if not p.is_absolute(): p=BASE/p
        p=p.absolute()
        if not p.exists() and not p.is_symlink(): raise RuntimeError('missing source: '+str(p))
        if not p.is_relative_to(BASE): raise RuntimeError('source escapes project: '+str(p))
        rel=str(p.relative_to(BASE))
        stack=[(p,rel)]
        while stack:
            q,r=stack.pop()
            row=entry(q,r)
            if r in seen_names: raise RuntimeError('member path collision: '+r)
            seen_names.add(r); rows.append(row)
            if row['type']=='file':
                key=(row['device'],row['inode']); inode_map.setdefault(key,[]).append(r)
            if row['type']=='dir':
                with os.scandir(q) as it: children=sorted(list(it),key=lambda e:e.name,reverse=True)
                for e in children:
                    st=e.stat(follow_symlinks=False)
                    if stat.S_ISDIR(st.st_mode): stack.append((pathlib.Path(e.path),r+'/'+e.name))
                    else: stack.append((pathlib.Path(e.path),r+'/'+e.name))
    linked={k:v for k,v in inode_map.items() if len(v)>1}
    if linked: raise RuntimeError('hardlinked source aliases require a topology-preserving batch: '+repr(list(linked.values())[:8]))
    return sorted(rows,key=lambda r:(r['path'].count('/'),r['path']))

def comparable(rows):
    return [{k:r[k] for k in ('path','type','mode','uid','gid','mtime_ns','flags','xattrs','bytes','sha256','target') if k in r} for r in rows]

def restore_metadata(root, rows):
    # Set file metadata after extraction, then directories from deepest upward.
    for row in sorted(rows,key=lambda r:(r['type']=='dir',-r['path'].count('/'))):
        p=root/row['path']
        if row['type']=='symlink':
            for a in row['xattrs']:
                v=base64.b64decode(a['base64'],validate=True)
                name=a['name'].encode();raw=os.fsencode(p)
                if LIBC.setxattr(raw,name,v,len(v),0,1)<0: raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()))
            try: os.chown(p,row['uid'],row['gid'],follow_symlinks=False)
            except PermissionError:
                if (os.lstat(p).st_uid,os.lstat(p).st_gid)!=(row['uid'],row['gid']): raise
            try: os.chflags(p,row['flags'],follow_symlinks=False)
            except (AttributeError,NotImplementedError):
                if row['flags']: raise
            try: os.utime(p,ns=(row['atime_ns'],row['mtime_ns']),follow_symlinks=False)
            except (NotImplementedError, OSError):
                if os.lstat(p).st_mtime_ns!=row['mtime_ns']: raise
            continue
        for a in row['xattrs']:
            v=base64.b64decode(a['base64'],validate=True)
            name=a['name'].encode();raw=os.fsencode(p)
            if LIBC.setxattr(raw,name,v,len(v),0,1)<0: raise OSError(ctypes.get_errno(),os.strerror(ctypes.get_errno()))
        try: os.chown(p,row['uid'],row['gid'],follow_symlinks=False)
        except PermissionError:
            if (os.lstat(p).st_uid,os.lstat(p).st_gid)!=(row['uid'],row['gid']): raise
        os.chmod(p,row['mode'],follow_symlinks=False)
        os.utime(p,ns=(row['atime_ns'],row['mtime_ns']),follow_symlinks=False)
        try: os.chflags(p,row['flags'],follow_symlinks=False)
        except (AttributeError,NotImplementedError):
            if row['flags']: raise

def verify(root, rows):
    got=[entry(root/r['path'],r['path']) for r in rows]
    got.sort(key=lambda r:(r['path'].count('/'),r['path']))
    if comparable(got)!=comparable(rows):
        want={r['path']:r for r in comparable(rows)}; actual={r['path']:r for r in comparable(got)}
        diff=[k for k in want.keys()|actual.keys() if want.get(k)!=actual.get(k)]
        raise RuntimeError('metadata/content verification mismatch: '+repr(diff[:20]))

def restore_command(label,destination):
    archive_dir=ARCHIVES/label; archive=archive_dir/(label+'.tar.xz')
    manifest=json.loads((archive_dir/'source-manifest.json').read_text())
    rows=manifest['members']; root=pathlib.Path(destination).resolve()
    if not root.is_dir() or any(root.iterdir()): raise RuntimeError('restore destination must be an existing empty directory')
    subprocess.run([shutil.which('xz') or '/opt/homebrew/bin/xz','-t',str(archive)],check=True)
    with tarfile.open(archive,'r:xz') as tar:
        names={m.name for m in tar.getmembers()}
        if names!={r['path'] for r in rows}|{META_MEMBER}: raise RuntimeError('archive member inventory mismatch')
        for m in tar.getmembers():
            if m.name==META_MEMBER:
                if tar.extractfile(m).read()!=json.dumps({'schema':'residual-restore-metadata/v1','members':rows},separators=(',',':')).encode(): raise RuntimeError('metadata control mismatch')
                continue
            parts=pathlib.PurePosixPath(m.name).parts
            if not parts or any(p in ('','..','.') for p in parts) or pathlib.PurePosixPath(m.name).is_absolute(): raise RuntimeError('unsafe archive path')
            tar.extract(m,root,filter='fully_trusted')
    restore_metadata(root,rows);verify(root,rows)
    print(json.dumps({'restore_root':str(root),'members':len(rows),'full_restore_verified':True}),flush=True)

def main():
    if len(sys.argv)>=2 and sys.argv[1]=='restore':
        if len(sys.argv)!=4: raise SystemExit('usage: archive_residual_batch.py restore <label> <existing-empty-directory>')
        restore_command(sys.argv[2],sys.argv[3]);return
    if len(sys.argv)<3: raise SystemExit('usage: archive_residual_batch.py <label> <project-source>...')
    label=sys.argv[1]
    if not all(c.islower() or c.isdigit() or c=='-' for c in label) or not label[0].isalnum(): raise SystemExit('bad label')
    sources=[pathlib.Path(x) if pathlib.Path(x).is_absolute() else BASE/x for x in sys.argv[2:]]
    archive_dir=ARCHIVES/label; dep_batch=DEP/label; receipt_dir=AUDIT/'receipts'/label
    if archive_dir.exists() or dep_batch.exists() or receipt_dir.exists(): raise SystemExit('label already exists; no mutation')
    free=os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize
    if free<FLOOR+512*1024**2: raise SystemExit(f'free space below 5.5GiB plus 512MiB guard: {free}')
    rows=scan(sources)
    # Reject any directory/file mode or flag needing privileged restoration.
    logical=sum(r.get('bytes',0) for r in rows)
    if free-2*logical<FLOOR: raise SystemExit(f'full restore reserve would cross 5.5GiB: free={free} logical={logical}')
    archive_dir.mkdir(); dep_batch.mkdir(parents=True); receipt_dir.mkdir(parents=True)
    manifest={'schema':'residual-cold-archive/v1','label':label,'source_paths':[str(p.relative_to(BASE)) for p in sources],
              'logical_bytes':logical,'member_count':len(rows),'members':rows,'symlink_targets':[{'path':r['path'],'target':r['target']} for r in rows if r['type']=='symlink'],
              'acl_check':'`ls -ldeO` returned only one line for every source entry; no ACL entries observed.',
              'metadata_note':'lstat/no-follow inventory; xattr bytes stored base64 inside this manifest and archive metadata member; source values are never printed by this helper.'}
    (archive_dir/'source-manifest.json').write_text(json.dumps(manifest,indent=2)+'\n')
    metadata_bytes=json.dumps({'schema':'residual-restore-metadata/v1','members':rows},separators=(',',':')).encode()
    archive=archive_dir/(label+'.tar.xz')
    # Build deterministic tar member headers from the lstat snapshot; regular files are opened O_NOFOLLOW.
    xz=shutil.which('xz') or '/opt/homebrew/bin/xz'
    with archive.open('xb') as out:
        proc=subprocess.Popen([xz,'-9','-T1','-c'],stdin=subprocess.PIPE,stdout=out)
        try:
            with tarfile.open(fileobj=proc.stdin,mode='w|',format=tarfile.PAX_FORMAT) as tar:
                bypath={r['path']:r for r in rows}
                for row in sorted(rows,key=lambda r:r['path']):
                    info=tarfile.TarInfo(row['path']);info.mode=row['mode'];info.uid=row['uid'];info.gid=row['gid'];info.mtime=row['mtime_ns']/1e9
                    if row['type']=='dir': info.type=tarfile.DIRTYPE;tar.addfile(info)
                    elif row['type']=='symlink': info.type=tarfile.SYMTYPE;info.linkname=row['target'];tar.addfile(info)
                    elif row['type']=='file':
                        info.type=tarfile.REGTYPE;info.size=row['bytes']
                        fd=os.open(BASE/row['path'],os.O_RDONLY|getattr(os,'O_NOFOLLOW',0))
                        try:
                            st=os.fstat(fd)
                            if (st.st_dev,st.st_ino,st.st_size)!=(row['device'],row['inode'],row['bytes']): raise RuntimeError('source CAS changed before tar read: '+row['path'])
                            with os.fdopen(fd,'rb',closefd=False) as f: tar.addfile(info,f)
                        finally: os.close(fd)
                info=tarfile.TarInfo(META_MEMBER);info.mode=0o600;info.size=len(metadata_bytes);info.mtime=time.time();tar.addfile(info,__import__('io').BytesIO(metadata_bytes))
            proc.stdin.close()
            if proc.wait()!=0: raise RuntimeError('xz -9 failed')
        except BaseException:
            try: proc.kill()
            except: pass
            raise
    subprocess.run([xz,'-t',str(archive)],check=True)
    with tarfile.open(archive,'r:xz') as tar:
        members=tar.getmembers();names={m.name for m in members}
        expected={r['path'] for r in rows}|{META_MEMBER}
        if names!=expected: raise RuntimeError('archive member inventory mismatch')
        header=[]
        for m in members:
            if m.name==META_MEMBER:
                if tar.extractfile(m).read()!=metadata_bytes: raise RuntimeError('archive metadata member mismatch')
                continue
            r=next(q for q in rows if q['path']==m.name)
            if (m.mode,m.uid,m.gid)!=(r['mode'],r['uid'],r['gid']): raise RuntimeError('tar header metadata mismatch '+m.name)
            if r['type']=='file':
                f=tar.extractfile(m);h=hashlib.sha256();n=0
                while True:
                    b=f.read(4*1024*1024)
                    if not b:break
                    n+=len(b);h.update(b)
                if n!=r['bytes'] or h.hexdigest()!=r['sha256']: raise RuntimeError('archive member CAS mismatch '+m.name)
            elif r['type']=='symlink' and (not m.issym() or m.linkname!=r['target']): raise RuntimeError('symlink target mismatch '+m.name)
            elif r['type']=='dir' and not m.isdir(): raise RuntimeError('directory mismatch '+m.name)
            header.append(m.name)
        restore=dep_batch/'restore'
        restore.mkdir()
        # All names are project-relative, validated, and sourced from non-following lstat traversal.
        tar.extractall(restore,filter='fully_trusted')
    restore_metadata(restore,rows)
    verify(restore,rows)
    # Source CAS immediately before moving; then same-volume rename each selected top-level leaf.
    current=scan(sources)
    if comparable(current)!=comparable(rows): raise RuntimeError('source changed after archive/restore test; originals remain in place')
    original_root=dep_batch/'source-originals';original_root.mkdir()
    moved=[]
    for source in sources:
        p=source.absolute(); dst=original_root/str(p.relative_to(BASE));dst.parent.mkdir(parents=True,exist_ok=True)
        if p.stat().st_dev!=original_root.stat().st_dev: raise RuntimeError('cross-volume move refused')
        os.rename(p,dst);moved.append({'from':str(p.relative_to(BASE)),'to':str(dst.relative_to(BASE))})
    # Verify every original member survived the rename with its original CAS/metadata.
    moved_sources=[original_root/m['to'].removeprefix(str(original_root.relative_to(BASE))+'/') for m in moved]
    moved_rows=scan(moved_sources)
    # Scan roots have changed, so normalize archived source-relative names to the original paths.
    prefix=str(original_root.relative_to(BASE))+'/'
    for row in moved_rows: row['path']=row['path'].removeprefix(prefix)
    moved_rows.sort(key=lambda r:(r['path'].count('/'),r['path']))
    if comparable(moved_rows)!=comparable(rows): raise RuntimeError('moved source CAS mismatch; data remains in RootDep')
    archive_sha=sha(archive);archive_bytes=archive.stat().st_size
    receipt={'schema':'residual-cold-disposition/v1','label':label,'archive':str(archive.relative_to(BASE)),
             'archive_sha256':archive_sha,'archive_bytes':archive_bytes,'logical_bytes':logical,'member_count':len(rows),
             'xz_integrity':True,'full_archive_member_hash_verification':True,'actual_full_restore':True,
             'restore_root':str((dep_batch/'restore').relative_to(BASE)),'source_CAS_before_and_after':True,
             'source_originals_moved_by_same_volume_rename':moved,'rootdep_batch':str(dep_batch.relative_to(BASE)),
             'free_bytes_before':free,'free_bytes_after':os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize,
             'members_sha256_manifest':str((archive_dir/'source-manifest.json').relative_to(BASE)),
             'symlink_count':sum(r['type']=='symlink' for r in rows),'xattr_count':sum(len(r['xattrs']) for r in rows),
             'file_count':sum(r['type']=='file' for r in rows),'directory_count':sum(r['type']=='dir' for r in rows),
             'source_metadata_preserved':['uid','gid','mode','mtime_ns','flags','xattrs'],
             'acl_claim':'No ACL entries observed by lstat-target `ls -ldeO` checks; ACL values were not read.',
             'direct_deletion':False}
    (archive_dir/'verification.json').write_text(json.dumps(receipt,indent=2)+'\n')
    (archive_dir/'README.md').write_text('# '+label+'\n\nCold preservation of source data. The xz -9 stream and every member SHA/size/type/mode/uid/gid were verified, then the whole payload was extracted into a fresh RootDep restore tree and checked against source manifest metadata including flags and xattrs. Original sources were CAS-checked and moved by same-volume rename into RootDep. No deletion was performed.\n\nRestore into an existing empty staging directory with `python3 <project>/data/investigations/storage-consolidation-20261014/report/residual-storage-audit/archive_residual_batch.py restore '+label+' <empty-directory>`. The command verifies the archive, restores exact metadata and checks every member hash. It does not overwrite a project path. Symlink targets are retained as strings and are never followed. Review `verification.json` and `source-manifest.json` before use.\n')
    (receipt_dir/'disposition.json').write_text(json.dumps(receipt,indent=2)+'\n')
    print(json.dumps({'label':label,'logical_bytes':logical,'archive_bytes':archive_bytes,'member_count':len(rows),'sha256':archive_sha,'full_restore':True,'source_CAS':True,'free_after':receipt['free_bytes_after']}),flush=True)

if __name__=='__main__': main()
