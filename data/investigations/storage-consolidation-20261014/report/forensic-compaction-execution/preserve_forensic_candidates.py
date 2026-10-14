#!/usr/bin/env python3
"""Losslessly archive, restore-verify, and quarantine exact forensic candidates."""
import hashlib,importlib.util,json,os,subprocess,sys,time
from pathlib import Path

BASE=Path('~/Documents/Dev/BalloonSpace')
REPORT=BASE/'data/investigations/storage-consolidation-20261014/report/forensic-compaction-execution'
INV=BASE/'data/investigations/storage-consolidation-20261014/report/forensic-compaction-review/candidate-inventory.json'
STAGE10=BASE/'data/investigations/storage-consolidation-20261014/root/release-reviewed-ready-stage10-20261014.json'
PREFLIGHT=REPORT/'fresh-preflight.json'
STATUS=REPORT/'disposition.json'
LABEL='consolidation-forensic-records-20261014'
ARCHIVE_HELPER=BASE/'data/investigations/storage-consolidation-20261014/root/archive_verified.py'
DEPRECATED=BASE/'__deprecated/forensic-records-reviewed-20261014'
spec=importlib.util.spec_from_file_location('ab',BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-b-20261014/archive_batch.py')
ab=importlib.util.module_from_spec(spec);spec.loader.exec_module(ab)
migrate=ab.migrate

def write_status(obj):
    tmp=STATUS.with_suffix('.json.tmp')
    tmp.write_text(json.dumps(obj,indent=2)+'\n')
    os.replace(tmp,STATUS)

def main():
    if STATUS.exists(): raise RuntimeError(f'Refusing overwrite: {STATUS}')
    pre=json.loads(PREFLIGHT.read_text())
    inv=json.loads(INV.read_text()); stage=json.loads(STAGE10.read_text())
    files=[f for g in inv['candidate_group_summaries'] for f in g['files']]
    if len(files)!=62 or len({x['path'] for x in files})!=62: raise RuntimeError('Candidate inventory changed or malformed')
    proof_paths={x['path'] for x in stage['retained_proofs']}
    base_rel='data/investigations/storage-consolidation-20261014/'
    intersection=[f['path'] for f in files if base_rel+f['path'] in proof_paths]
    if intersection: raise RuntimeError('Stage10 retained-proof overlap; stop: '+repr(intersection))
    if pre['stage10_retained_proof_intersection'] or pre['candidate_count']!=62: raise RuntimeError('Preflight Stage10 gate failed')
    if hashlib.sha256(INV.read_bytes()).hexdigest()!=pre['candidate_inventory_sha256']: raise RuntimeError('Candidate inventory changed since preflight')
    if hashlib.sha256(STAGE10.read_bytes()).hexdigest()!=pre['stage10_receipt_sha256']: raise RuntimeError('Stage10 receipt changed since preflight')
    expected=[{'path':base_rel+f['path'],'bytes':f['bytes'],'sha256':f['sha256'],'group':f['group']} for f in files]
    got=[{'path':x['path'],'bytes':x['bytes'],'sha256':x['sha256'],'group':x['group']} for x in pre['records']]
    if sorted(expected,key=lambda x:x['path'])!=sorted(got,key=lambda x:x['path']): raise RuntimeError('Preflight exact candidate set mismatch')
    sources=[BASE/x['path'] for x in expected]
    for p,x in zip(sources,expected):
        if not p.is_file() or p.is_symlink(): raise RuntimeError(f'Candidate absent or no longer regular: {p}')
        e=migrate.manifest(p)[0]
        if e['bytes']!=x['bytes'] or e['sha256']!=x['sha256']: raise RuntimeError(f'Candidate changed: {p}')
    ctrl=BASE/'data/archives'/LABEL
    restore=BASE/'data/investigations/storage-consolidation-20261014/root/restoration'/LABEL
    if ctrl.exists() or ctrl.is_symlink() or restore.exists() or restore.is_symlink() or DEPRECATED.exists() or DEPRECATED.is_symlink():
        raise RuntimeError('Archive, restore, or quarantine destination collision; refusing overwrite')
    logical=sum(x['bytes'] for x in expected)
    free=os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize
    floor=int(5.5*1024**3)
    if free-2*logical<=floor: raise RuntimeError(f'Insufficient guarded free space: free={free}, logical={logical}')
    ab.verify_acl_flags(sources)
    lsof=ab.lsof_empty(sources)
    if any(x['open_entries'] for x in lsof): raise RuntimeError('Candidate acquired an open-file consumer')
    state={'schema':1,'label':LABEL,'state':'capturing','inventory':str(INV.relative_to(BASE)),
           'inventory_sha256':pre['candidate_inventory_sha256'],'stage10_receipt':str(STAGE10.relative_to(BASE)),
           'stage10_receipt_sha256':pre['stage10_receipt_sha256'],'stage10_retained_proofs_count':pre['stage10_retained_proofs_count'],
           'stage10_intersection':[],'candidate_count':len(expected),'candidate_group_counts':pre['candidate_group_counts'],
           'logical_bytes':logical,'free_bytes_before_capture':free,'reserve_floor_bytes':floor,
           'source_identity':'Forensic records preserve historical coverage, duplicate, release-plan/action, and Git inventory evidence as recorded. This package does not claim the content is rebuildable or a current proof. The authoritative source identity is the pinned candidate inventory and original byte hash for each exact path.',
           'lsof_before':lsof,'candidates':expected,'moves':[],'started_epoch':time.time()}
    write_status(state)
    cmd=[sys.executable,str(ARCHIVE_HELPER),LABEL,*[x['path'] for x in expected],'--project-relative','--preserve-known-xattrs','--min-free-gib=5.5']
    subprocess.run(cmd,cwd=BASE,check=True)
    verification=json.loads((ctrl/'verification.json').read_text())
    if not all(verification.get(k) for k in ('xz_integrity','member_hash_verification','full_restore')):
        raise RuntimeError('Archive verification failed; originals remain untouched')
    manifest=json.loads((ctrl/'source-manifest.json').read_text())['items']
    if len(manifest)!=len(sources): raise RuntimeError('Archive inventory item count mismatch')
    ab.apply_exact_mtimes(restore,manifest)
    for item in manifest:
        src=BASE/item['source']; out=restore/item['member_root']
        ab.compare_tree(src,out,item['manifest'])
        if len(item['manifest'])!=1: raise RuntimeError(f'Candidate unexpectedly expanded beyond regular-file leaf: {src}')
        s=src.lstat();r=out.lstat()
        if (s.st_uid,s.st_gid)!=(504,20) or (r.st_uid,r.st_gid)!=(504,20): raise RuntimeError(f'uid/gid mismatch at {src}')
        if stat_flags(s) or stat_flags(r): raise RuntimeError(f'File flags differ/nonzero at {src}')
    restored=[restore/x['member_root'] for x in manifest]
    ab.verify_acl_flags(sources+restored)
    lsof_after=ab.lsof_empty(sources)
    state.update(state='archive_and_full_restore_verified',archive=str((ctrl/(LABEL+'.tar.xz')).relative_to(BASE)),
                 archive_sha256=migrate.digest(ctrl/(LABEL+'.tar.xz')),archive_bytes=(ctrl/(LABEL+'.tar.xz')).stat().st_size,
                 verification=verification,exact_nanosecond_mtime_reapplied=True,
                 independent_filetype_mode_uid_gid_sha256_xattr_comparison=True,lsof_after_restore=lsof_after,
                 restore_roots=len(restored),restore_comparison_completed_epoch=time.time())
    write_status(state)
    for item,src in zip(manifest,sources):
        rel=Path(item['source']); out=restore/item['member_root']
        source_dest=DEPRECATED/'source'/rel; restore_dest=DEPRECATED/'restore'/rel
        if source_dest.exists() or source_dest.is_symlink() or restore_dest.exists() or restore_dest.is_symlink():
            raise RuntimeError(f'Quarantine path collision: {source_dest} / {restore_dest}')
        live=ab.lsof_empty([src])
        if live[0]['open_entries']: raise RuntimeError(f'New source consumer before move: {src}')
        ab.compare_tree(src,out,item['manifest'])
        if src.lstat().st_dev!=BASE.stat().st_dev or out.lstat().st_dev!=BASE.stat().st_dev:
            raise RuntimeError('Same-volume rename requirement failed')
        suffix=hashlib.sha256(item['source'].encode()).hexdigest()[:12]
        migrate.move(str(src),str(source_dest),LABEL+'-src-'+suffix)
        migrate.move(str(out),str(restore_dest),LABEL+'-restore-'+suffix)
        ab.compare_tree(source_dest,restore_dest,item['manifest'])
        state['moves'].append({'source':item['source'],'group':next(x['group'] for x in expected if x['path']==item['source']),
                               'source_quarantine':str(source_dest.relative_to(BASE)),
                               'restore_quarantine':str(restore_dest.relative_to(BASE)),
                               'source_restore_equal_after_move':True,'source_manifest_entries':1,
                               'same_volume':True,'lsof_before_move':live})
        state.update(state='moving',moved_roots=len(state['moves']))
        write_status(state)
    state.update(state='completed',moved_roots=len(state['moves']),completed_epoch=time.time(),
                 deprecated_boundary=str(DEPRECATED.relative_to(BASE)),
                 deletion_count=0,physical_space_reclaimed_bytes=0,
                 helper_metadata_outside_disposable_boundary=str(restore.relative_to(BASE)))
    write_status(state)
    print(json.dumps({'state':'completed','label':LABEL,'candidate_count':len(expected),'logical_bytes':logical,
                      'archive':state['archive'],'archive_sha256':state['archive_sha256'],
                      'archive_bytes':state['archive_bytes'],'deprecated_boundary':state['deprecated_boundary'],
                      'free_bytes_after':os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize},indent=2),flush=True)

def stat_flags(s):
    return getattr(s,'st_flags',0)

if __name__=='__main__':main()
