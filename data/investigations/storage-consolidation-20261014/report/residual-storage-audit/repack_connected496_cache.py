#!/usr/bin/env python3
"""Conserve Connected496's verified gzip TAR as an equivalent xz TAR stream."""
import hashlib, json, lzma, os, pathlib, stat, subprocess, sys, tarfile
from decimal import Decimal

BASE = pathlib.Path('~/Documents/Dev/BalloonSpace')
SRC = BASE/'data/exports/connected496-cpu-profile-20261011-0143/COLD-CACHES-20261011-0201.tar.gz'
REVIEW = BASE/'data/investigations/storage-consolidation-20261014/report/residual-storage-audit/connected496-gzip-stream-review.json'
LABEL = 'connected496-cold-cache-xz9-20261014'
PKG = BASE/'data/archives'/LABEL
XZ = PKG/'COLD-CACHES-20261011-0201.tar.xz'
DEP = BASE/'__deprecated/residual-reviewed-20261014'/LABEL
REPORT = BASE/'data/investigations/storage-consolidation-20261014/report/residual-storage-audit'
EXPECTED_OLD_SHA = '483dd02d9de4a5ae8dad4cb89ae31b2f39b3408de04ce730bc14e24fc474095a'
sys.path.insert(0,str(REPORT))
import archive_residual_batch as archive_helper

def sha_file(path):
    h=hashlib.sha256()
    with open(path,'rb') as f:
        for b in iter(lambda:f.read(4*1024*1024),b''): h.update(b)
    return h.hexdigest()

def attrs(path):
    st=os.lstat(path); archive_helper.acl_check(path)
    return {'mode':stat.S_IMODE(st.st_mode),'uid':st.st_uid,'gid':st.st_gid,'mtime_ns':st.st_mtime_ns,
            'flags':getattr(st,'st_flags',0),'size':st.st_size,'device':st.st_dev,'inode':st.st_ino,
            'xattrs':archive_helper.xattrs(path)}

def safe_rel(name):
    p=pathlib.PurePosixPath(name)
    if p.is_absolute() or not p.parts or any(x in ('..','.') for x in p.parts): raise RuntimeError('unsafe tar path '+name)
    return pathlib.Path(*p.parts)

def member_mtime_ns(member):
    return int(Decimal(member.pax_headers.get('mtime',str(member.mtime)))*Decimal(1_000_000_000))

def main():
    review=json.loads(REVIEW.read_text())
    if not SRC.is_file(): raise SystemExit('source missing')
    if PKG.exists() and not XZ.is_file(): raise SystemExit('archive package exists without complete xz payload')
    if review['compressed_sha256']!=EXPECTED_OLD_SHA or sha_file(SRC)!=EXPECTED_OLD_SHA: raise SystemExit('gzip source SHA mismatch')
    subprocess.run(['gzip','-t',str(SRC)],check=True)
    lsof=subprocess.run(['lsof','--',str(SRC)],capture_output=True,text=True)
    if lsof.stdout.strip().splitlines()[1:]: raise SystemExit('gzip source is open; abort')
    source_meta=attrs(SRC)
    free=os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize
    expected={m['name']:m for m in review['member_records']}
    if len(expected)!=review['member_count']: raise SystemExit('duplicate path in source inventory')
    # Build a cold xz stream from gzip's decompressed TAR bytes; resume only a complete xz.
    if not XZ.exists():
        PKG.mkdir(parents=True,exist_ok=True)
        with XZ.open('xb') as out:
            gz=subprocess.Popen(['gzip','-cd','--',str(SRC)],stdout=subprocess.PIPE)
            xz=subprocess.Popen(['xz','-9','-T1','-c'],stdin=gz.stdout,stdout=out)
            gz.stdout.close()
            xcode=xz.wait(); gcode=gz.wait()
            if xcode or gcode: raise RuntimeError(f'conversion failed gzip={gcode} xz={xcode}')
    subprocess.run(['xz','-t',str(XZ)],check=True)
    if sha_file(XZ)==EXPECTED_OLD_SHA: raise RuntimeError('impossible archive/source SHA equality')
    actual_records=[]; seen=set(); hstream=hashlib.sha256(); stream_bytes=0
    restore=DEP/'restore'
    reuse_restore=restore.exists()
    if reuse_restore and (restore.is_symlink() or not restore.is_dir()): raise RuntimeError('RootDep restore path is not an ordinary directory')
    if not reuse_restore: restore.mkdir(parents=True)
    dirs=[]; symlinks=[]
    class HashReader:
        def __init__(self,f): self.f=f
        def read(self,n=-1):
            nonlocal stream_bytes
            b=self.f.read(n)
            if b: hstream.update(b); stream_bytes+=len(b)
            return b
    with lzma.open(XZ,'rb') as raw:
        hr=HashReader(raw)
        with tarfile.open(fileobj=hr,mode='r|') as tf:
            for m in tf:
                name=m.name
                if name in seen: raise RuntimeError('duplicate tar path '+name)
                seen.add(name)
                p=safe_rel(name)
                if name not in expected: raise RuntimeError('member not in old gzip inventory '+name)
                old=expected[name]
                kind='file' if m.isfile() else 'dir' if m.isdir() else 'symlink' if m.issym() else 'other'
                row={'name':name,'type':kind,'uid':m.uid,'gid':m.gid,'mode':m.mode,'mtime_ns':member_mtime_ns(m),'size':m.size}
                if (kind, m.uid, m.gid, m.mode)!=(old['type'],old['uid'],old['gid'],old['mode']): raise RuntimeError('member metadata differs from source inventory '+name)
                if m.uid!=os.getuid() or m.gid!=os.getgid(): raise RuntimeError('actual restore would not preserve UID/GID '+name)
                if m.pax_headers:
                    row['pax_headers']=m.pax_headers
                if kind=='file':
                    logical=m.size; row['sha256']=None
                    inf=tf.extractfile(m); digest=hashlib.sha256(); n=0
                    outpath=restore/p; outpath.parent.mkdir(parents=True,exist_ok=True)
                    if outpath.exists() or outpath.is_symlink():
                        st0=os.lstat(outpath)
                        if not stat.S_ISREG(st0.st_mode): raise RuntimeError('existing restore leaf is not regular '+name)
                        f=open(outpath,'rb')
                    else:
                        f=outpath.open('xb')
                    with f:
                        while True:
                            b=inf.read(4*1024*1024)
                            if not b: break
                            if reuse_restore:
                                oldb=f.read(len(b))
                                if oldb!=b: raise RuntimeError('existing restore bytes mismatch '+name)
                            else: f.write(b)
                            digest.update(b); n+=len(b)
                        if reuse_restore and f.read(1): raise RuntimeError('existing restore has extra bytes '+name)
                    row['sha256']=digest.hexdigest()
                    if n!=old['size'] or digest.hexdigest()!=old['sha256']: raise RuntimeError('member body SHA differs '+name)
                    if not reuse_restore:
                        os.chmod(outpath,m.mode); os.utime(outpath,ns=(row['mtime_ns'],row['mtime_ns']),follow_symlinks=False)
                    actual_records.append(row)
                elif kind=='dir':
                    logical=0; dirs.append((restore/p,m));
                    (restore/p).mkdir(parents=True,exist_ok=True); actual_records.append(row)
                elif kind=='symlink':
                    logical=0; row['linkname']=m.linkname
                    if m.linkname!=old.get('linkname'): raise RuntimeError('symlink target differs '+name)
                    symlinks.append((restore/p,m)); actual_records.append(row)
                else: raise RuntimeError('unsupported special member '+name)
        # Drain the decoder after tar end markers so the exact raw TAR stream digest includes trailing bytes.
        while hr.read(4*1024*1024): pass
    if set(expected)!=seen: raise RuntimeError('new xz member inventory differs from source gzip')
    if stream_bytes!=review['decompressed_tar_stream_bytes'] or hstream.hexdigest()!=review['decompressed_tar_stream_sha256']:
        raise RuntimeError('new xz does not preserve exact decompressed TAR stream')
    # Create symlinks last, ensuring no extraction operation traverses one.
    for path,m in symlinks:
        path.parent.mkdir(parents=True,exist_ok=True)
        if path.is_symlink():
            if os.readlink(path)!=m.linkname: raise RuntimeError('existing restore symlink target mismatch '+str(path))
        elif path.exists(): raise RuntimeError('existing restore symlink path is not a symlink '+str(path))
        else:
            os.symlink(m.linkname,path)
            try: os.utime(path,ns=(member_mtime_ns(m),member_mtime_ns(m)),follow_symlinks=False)
            except (NotImplementedError, OSError): pass
    # Restore directory metadata after children.
    for path,m in sorted(dirs,key=lambda x:len(x[0].parts),reverse=True):
        if not reuse_restore:
            os.chmod(path,m.mode); os.utime(path,ns=(member_mtime_ns(m),member_mtime_ns(m)))
    # Verify restored entries without following symlinks.
    for r in actual_records:
        p=restore/safe_rel(r['name']); st=os.lstat(p)
        if (stat.S_IMODE(st.st_mode),st.st_uid,st.st_gid,st.st_mtime_ns)!=(r['mode'],r['uid'],r['gid'],r['mtime_ns']): raise RuntimeError('restore metadata mismatch '+r['name'])
        if archive_helper.xattrs(p): raise RuntimeError('restore produced unexpected extended attributes '+r['name'])
        if r['type']=='file' and (st.st_size!=r['size'] or sha_file(p)!=r['sha256']): raise RuntimeError('restore CAS mismatch '+r['name'])
        if r['type']=='symlink' and os.readlink(p)!=r['linkname']: raise RuntimeError('restore symlink mismatch '+r['name'])
    # Snapshot the gzip carrier metadata and stream inventory for its exact original preservation.
    source_manifest={'schema':'connected496-gzip-carrier-and-tar-inventory/v1','source_path':str(SRC.relative_to(BASE)),
       'source_sha256':EXPECTED_OLD_SHA,'source_bytes':source_meta['size'],'source_metadata':source_meta,
       'source_acl_check':'`ls -ldeO` showed no ACL entries; ACL values were not read.',
       'original_cache_receipt':str((BASE/'data/exports/connected496-cpu-profile-20261011-0143/comparison-20261011-0201/CACHE-ARCHIVE-RECEIPT.json').relative_to(BASE)),
       'original_decompressed_tar_stream_bytes':review['decompressed_tar_stream_bytes'],
       'original_decompressed_tar_stream_sha256':review['decompressed_tar_stream_sha256'],
       'original_member_records':review['member_records'],'new_member_records':actual_records,
       'member_inventory_exact_match':True,'member_file_hashes_exact_match':True,
       'container_repack_note':'The new xz preserves the exact decompressed TAR byte stream and all member bytes/headers. It does not reproduce the original gzip carrier bytes; source gzip SHA and carrier metadata are retained separately.'}
    (PKG/'source-manifest.json').write_text(json.dumps(source_manifest,indent=2)+'\n')
    # Source CAS immediately before same-volume rename; original gzip is retained intact in RootDep.
    if sha_file(SRC)!=EXPECTED_OLD_SHA or attrs(SRC)!=source_meta: raise RuntimeError('source gzip changed before move')
    DEP.mkdir(parents=True,exist_ok=True); srcdst=DEP/'source-originals'/str(SRC.relative_to(BASE)); srcdst.parent.mkdir(parents=True,exist_ok=True)
    if os.stat(SRC).st_dev!=os.stat(DEP).st_dev: raise RuntimeError('cross-volume move refused')
    os.rename(SRC,srcdst)
    if sha_file(srcdst)!=EXPECTED_OLD_SHA or attrs(srcdst)!=source_meta: raise RuntimeError('moved original gzip CAS/metadata mismatch')
    receipt={'schema':'residual-cold-disposition/v1','label':LABEL,'archive':str(XZ.relative_to(BASE)),
       'archive_sha256':sha_file(XZ),'archive_bytes':XZ.stat().st_size,'logical_bytes':review['decompressed_tar_stream_bytes'],
       'archive_metadata':attrs(XZ),
       'member_count':review['member_count'],'xz_integrity':True,'full_archive_member_hash_verification':True,
       'actual_full_restore':True,'restore_root':str(restore.relative_to(BASE)),'source_CAS_before_and_after':True,
       'source_originals_moved_by_same_volume_rename':[{'from':str(SRC.relative_to(BASE)),'to':str(srcdst.relative_to(BASE))}],
       'rootdep_batch':str(DEP.relative_to(BASE)),'source_gzip_sha256':EXPECTED_OLD_SHA,
       'source_gzip_metadata_preserved':True,'decompressed_tar_stream_sha256':hstream.hexdigest(),
       'decompressed_tar_stream_bytes':stream_bytes,'new_xz_saves_bytes_vs_gzip':review['compressed_bytes']-XZ.stat().st_size,
       'new_xz_savings_fraction':round(1-XZ.stat().st_size/review['compressed_bytes'],6),
       'direct_deletion':False,'free_bytes_before':free,'free_bytes_after':os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize}
    (PKG/'verification.json').write_text(json.dumps(receipt,indent=2)+'\n')
    (PKG/'README.md').write_text('# '+LABEL+'\n\nThe original gzip carrier was fully verified before this conversion. `COLD-CACHES-20261011-0201.tar.xz` is an xz -9 recompression of the exact decompressed TAR byte stream: member inventory, each regular-file SHA, member type, mode, UID/GID, and symlink targets were checked, and a fresh full restore passed. The original gzip carrier is preserved byte-for-byte under RootDep with its SHA and container metadata in `source-manifest.json`; no bit-exact gzip regeneration claim is made.\n\nSee `verification.json` for the archive SHA, actual restore and source CAS. The archive is not a build cache lease. Restore its payload to an empty staging location for recovery; inspect `source-manifest.json` first.\n')
    (REPORT/'connected496-gzip-repack-receipt.json').write_text(json.dumps(receipt,indent=2)+'\n')
    print(json.dumps(receipt),flush=True)

if __name__=='__main__': main()
