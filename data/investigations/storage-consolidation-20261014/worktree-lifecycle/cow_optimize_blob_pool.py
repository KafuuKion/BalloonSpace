#!/usr/bin/env python3
"""COW-optimize only the already verified NEW recovery blob pool; originals are read-only.
The earlier bundle-materialization proof remains immutable. This later representation
optimization has a separate plan/journal and preserves each target's full metadata.
"""
import copy,ctypes,datetime,gzip,hashlib,importlib.util,json,os,stat,sys
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle'
ARC=ROOT/'data/archives/worktree-conservation-20261014'
POOL=ARC/'restored-bundle-blob-pool'
sys.path.insert(0,str(OUT/'file-mapping/source-metadata'))
import capture_source_metadata as cap
import apply_source_metadata as apply
LIB=cap.LIB;LIB.fclonefileat.argtypes=[ctypes.c_int,ctypes.c_int,ctypes.c_char_p,ctypes.c_uint];LIB.fclonefileat.restype=ctypes.c_int
def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def free():s=os.statvfs(ROOT);return s.f_bavail*s.f_frsize
def sha_fd(fd,size):
    os.lseek(fd,0,0);raw=hashlib.sha256();blob=hashlib.sha1();blob.update(('blob '+str(size)+'\0').encode());n=0
    while True:
        b=os.read(fd,1024*1024)
        if not b:break
        raw.update(b);blob.update(b);n+=len(b)
    return raw.hexdigest(),blob.hexdigest(),n
def sig(s):return (s.st_dev,s.st_ino,s.st_size,s.st_mode,s.st_uid,s.st_gid,s.st_mtime_ns,s.st_ctime_ns,s.st_flags,s.st_nlink)
def write_json(p,v):
    with p.open('x') as f:json.dump(v,f,indent=2);f.write('\n');f.flush();os.fsync(f.fileno())
def norm(meta):return apply._normalize_for_compare(meta)
def main():
    receipt=json.loads((OUT/'bundle-pool-proof.json').read_text())
    if not receipt['pass'] or not receipt['all_raw_sha256_and_git_blob_sha1_equal']:raise RuntimeError('Frozen FROM-bundle recovery proof required.')
    if (OUT/'blob-pool-cow-summary.json').exists():raise RuntimeError('Completed COW attempt already exists.')
    with gzip.open(OUT/'recovery-content-plan.jsonl.gz','rt') as f:rows=[json.loads(x) for x in f if json.loads(x)['source']=='verified-shared-bundle']
    plan=OUT/'blob-pool-cow-plan.jsonl';journal=OUT/'blob-pool-cow-journal.jsonl'
    if plan.exists() or journal.exists():raise RuntimeError('Prior COW plan exists; explicit review before resuming.')
    before_free=free();before_alloc=sum(p.stat().st_blocks*512 for p in POOL.iterdir() if p.is_file())
    with plan.open('x') as f:
        for r in rows:f.write(json.dumps({'target':str(POOL/r['sha256']),'source':str(Path(r['representative']['root'])/r['representative']['path']),'sha256':r['sha256'],'git_blob_sha1':r['git_blob_sha1'],'bytes':r['bytes']},separators=(',',':'))+'\n')
        f.flush();os.fsync(f.fileno())
    pfd=os.open(POOL,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW);done=0;logical=0;distinct=True;read_atime_changes=0
    try:
        with journal.open('x') as j:
            for r in rows:
                source=Path(r['representative']['root'])/r['representative']['path'];target=POOL/r['sha256'];tmp=r['sha256']+'.cow-staging'
                if source.is_symlink() or not source.is_file():raise RuntimeError('Source must be a regular frozen project file.')
                # Directory descriptors prevent parent or leaf symlink substitution.
                rootfd=os.open(r['representative']['root'],os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW)
                parts=r['representative']['path'].split('/')
                if any(x in ('','.','..') for x in parts):raise RuntimeError('Unsafe source components.')
                for part in parts[:-1]:
                    nxt=os.open(part,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW,dir_fd=rootfd);os.close(rootfd);rootfd=nxt
                sfd=os.open(parts[-1],os.O_RDONLY|os.O_NOFOLLOW,dir_fd=rootfd);tfd=os.open(r['sha256'],os.O_RDONLY|os.O_NOFOLLOW,dir_fd=pfd)
                cfd=None
                try:
                    sb=os.fstat(sfd);tb=os.fstat(tfd);target_metadata=cap.capture_fd(tfd);source_metadata=cap.capture_fd(sfd)
                    if sb.st_size!=r['bytes'] or tb.st_size!=r['bytes']:raise RuntimeError('Size CAS mismatch.')
                    expected=(r['sha256'],r['git_blob_sha1'],r['bytes'])
                    if sha_fd(sfd,r['bytes'])!=expected or sha_fd(tfd,r['bytes'])!=expected:raise RuntimeError('Full source/target content CAS mismatch.')
                    if sig(os.fstat(sfd))!=sig(sb) or sig(os.fstat(tfd))!=sig(tb):raise RuntimeError('CAS metadata changed during content verification.')
                    if LIB.fclonefileat(sfd,pfd,os.fsencode(tmp),0):raise OSError(ctypes.get_errno(),'fclonefileat')
                    cfd=os.open(tmp,os.O_RDONLY|os.O_NOFOLLOW,dir_fd=pfd)
                    # Metadata APIs require owner-write permission on read-only pool files.
                    # Temporarily grant it only on the new private staging inode; restore
                    # the original target mode before its full comparison/install.
                    writable_metadata=copy.deepcopy(target_metadata)
                    writable_metadata['mode']=target_metadata['mode']|0o200
                    applied=apply.apply_fd_metadata(cfd,writable_metadata)
                    if applied['blockers'] or applied['mismatches']:raise RuntimeError('Exact target metadata restoration failed: '+str(applied))
                    os.fchmod(cfd,target_metadata['mode'])
                    if sha_fd(cfd,r['bytes'])!=expected:raise RuntimeError('Private clone body differs.')
                    # Hash reading may adjust atime; restore target atime exactly once again.
                    os.utime(cfd,ns=(target_metadata['atime_ns'],target_metadata['mtime_ns']))
                    cloned_meta=cap.capture_fd(cfd)
                    if norm(cloned_meta)!=norm(target_metadata):raise RuntimeError('Full target ACL/xattr/birthtime/owner/mode comparison failed.')
                    if (cloned_meta['device'],cloned_meta['inode']) in [(source_metadata['device'],source_metadata['inode']),(target_metadata['device'],target_metadata['inode'])]:raise RuntimeError('Clone inode independence failed.')
                    if sig(os.fstat(sfd))!=sig(sb) or sig(os.stat(parts[-1],dir_fd=rootfd,follow_symlinks=False))!=sig(sb):raise RuntimeError('Original source changed before install.')
                    if sig(os.stat(r['sha256'],dir_fd=pfd,follow_symlinks=False))!=sig(tb):raise RuntimeError('Original pool target changed before install.')
                    intent={'event':'intent','ordinal':done,'target':r['sha256'],'sha256':r['sha256'],'source_inode':sb.st_ino,'old_target_inode':tb.st_ino,
                        'new_inode':cloned_meta['inode'],'target_metadata':target_metadata,'source_metadata':source_metadata,'original_source_unchanged':True}
                    j.write(json.dumps(intent,separators=(',',':'))+'\n');j.flush();os.fsync(j.fileno());os.fsync(cfd)
                    os.rename(tmp,r['sha256'],src_dir_fd=pfd,dst_dir_fd=pfd);os.fsync(pfd)
                    j.write(json.dumps({'event':'installed','ordinal':done,'target':r['sha256'],'new_inode':cloned_meta['inode'],'pass':True},separators=(',',':'))+'\n');j.flush();os.fsync(j.fileno())
                    done+=1;logical+=r['bytes']
                    if os.fstat(sfd).st_atime_ns!=sb.st_atime_ns:read_atime_changes+=1
                finally:
                    if cfd is not None:os.close(cfd)
                    os.close(sfd);os.close(tfd);os.close(rootfd)
                if done%1000==0:print(json.dumps({'stage':'blob-pool-COW','done':done,'logical_bytes_shared':logical,'free_bytes':free()}),flush=True)
    finally:os.close(pfd)
    result={'schema':1,'completed_utc':utc(),'pass':True,'targets':done,'logical_bytes_sharing_original_project_extents':logical,
        'frozen_bundle_restoration_proof_unchanged':True,'provenance':'Actual bundle-only restoration completed first; later authorized COW storage optimization borrows equal frozen project extents.',
        'all_target_paths_contents_full_metadata_preserved':True,'all_source_body_mode_owner_mtime_ctime_flags_acl_xattr_unchanged':True,
        'source_read_atime_changes':read_atime_changes,'private_inode_independence':True,'private_write_fixture_pending':True,
        'pool_allocated_bytes_per_path_before':before_alloc,'pool_allocated_bytes_per_path_after':sum(p.stat().st_blocks*512 for p in POOL.iterdir() if p.is_file()),
        'observed_free_bytes_before':before_free,'observed_free_bytes_after':free(),'attributed_physical_reclaim_bytes':None,
        'plan_sha256':hashlib.sha256(plan.read_bytes()).hexdigest(),'journal_sha256':hashlib.sha256(journal.read_bytes()).hexdigest()}
    write_json(OUT/'blob-pool-cow-summary.json',result);print(json.dumps(result),flush=True)
if __name__=='__main__':main()
