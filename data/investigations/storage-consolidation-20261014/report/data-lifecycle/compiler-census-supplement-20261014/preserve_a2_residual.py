#!/usr/bin/env python3
"""Archive, fully restore-verify, then conserve residual mixed A2-topic leaves."""
import hashlib,importlib.util,json,os,subprocess,sys,time
from pathlib import Path

BASE=Path('~/Documents/Dev/BalloonSpace')
R=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/compiler-census-supplement-20261014'
CENSUS=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/compiler-census-open-paths-stage8.json'
PREFLIGHT=R/'fresh-preflight-a2-residual.json'
LABEL='compiler-census-a2-residual-mixed-20261014'
ARCHIVE_HELPER=BASE/'data/investigations/storage-consolidation-20261014/root/archive_verified.py'
DEPRECATED=BASE/'__deprecated/supplement-census-reviewed-20261014'/LABEL
spec=importlib.util.spec_from_file_location('archive_batch',BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-b-20261014/archive_batch.py')
ab=importlib.util.module_from_spec(spec);spec.loader.exec_module(ab)
migrate=ab.migrate
STATUS=R/'a2-residual-batch-disposition.json'

def write_status(obj):
    tmp=STATUS.with_suffix('.json.tmp')
    tmp.write_text(json.dumps(obj,indent=2)+'\n')
    os.replace(tmp,STATUS)

def digest(p):return migrate.digest(p)

def main():
    if STATUS.exists(): raise RuntimeError(f'Refusing to overwrite existing status: {STATUS}')
    if not PREFLIGHT.is_file(): raise RuntimeError('Fresh preflight is required')
    pre=json.loads(PREFLIGHT.read_text())
    if not pre['acl_flags'].startswith('PASS') or not pre['lsof'].startswith('PASS') or not pre['owner'].startswith('PASS'):
        raise RuntimeError('Preflight has a failed safety check')
    records=pre['records']; paths=[x['census_row']['path'] for x in records]
    if len(paths)!=50: raise RuntimeError(f'Unexpected current residual scope: {len(paths)} roots')
    sources=[BASE/p for p in paths]
    for p in sources:
        if not os.path.lexists(p) or p.is_symlink(): raise RuntimeError(f'Candidate absent or symlink; refresh census: {p}')
    for i,a in enumerate(sources):
        for b in sources[i+1:]:
            if a in b.parents or b in a.parents: raise RuntimeError(f'Overlapping roots: {a}, {b}')
    ctrl=BASE/'data/archives'/LABEL
    restore=BASE/'data/investigations/storage-consolidation-20261014/root/restoration'/LABEL
    if ctrl.exists() or ctrl.is_symlink() or restore.exists() or restore.is_symlink() or DEPRECATED.exists() or DEPRECATED.is_symlink():
        raise RuntimeError('Archive, restore, or disposition already exists; refusing overwrite')
    if any('__deprecated' in Path(p).parts for p in paths): raise RuntimeError('Nested __deprecated owner boundary in scope')
    logical=sum(x['fresh_logical_bytes'] for x in records)
    free=os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize
    min_free=int(5.5*1024**3)
    if free-2*logical<=min_free: raise RuntimeError(f'Archive/restore reserve check failed: free={free}, logical={logical}')
    for x,p in zip(records,sources):
        m=migrate.manifest(p)
        mh=hashlib.sha256(json.dumps(m,sort_keys=True,separators=(',',':')).encode()).hexdigest()
        if mh!=x['manifest_sha256']: raise RuntimeError(f'Source changed since preflight: {p}')
    ab.verify_acl_flags(sources)
    lsof_before=ab.lsof_empty(sources)
    plan={'schema':1,'label':LABEL,'state':'capturing','census':str(CENSUS.relative_to(BASE)),
          'preflight':str(PREFLIGHT.relative_to(BASE)),'queue_rows':len(json.loads(CENSUS.read_text())['remaining_roots']),
          'candidate_roots':len(paths),'current_logical_bytes':logical,'current_free_bytes':free,'reserve_floor_bytes':min_free,
          'scope':'Residual non-SVG leaves in A2-owned topics, excluding all 123 exact A2-assigned source paths proven absent by A2 final audit.',
          'a2_receipt_hashes':{'completion.json':pre['a2_completion_sha256'],'final-source-path-audit.json':pre['a2_final_source_audit_sha256']},
          'classification':'valuable cold mixed build/test evidence; not cache-only; no rebuildability claim; retain full root',
          'source_identity_evidence':[{'path':x['census_row']['path'],'index_package':x['census_row']['index_package'],
                                       'source_identity':x['census_row']['source_identity'],'recovery':x['census_row'].get('recovery'),
                                       'recovery_assessment':x['census_row'].get('recovery_assessment'),
                                       'lifecycle':x['census_row'].get('lifecycle'),'crosswalk_context':x.get('crosswalk_context'),
                                       'profile_identity':'Unknown unless explicitly established by cited package evidence; retained as cold evidence, never inferred from filename.'} for x in records],
          'lsof_before':lsof_before,'moves':[],'started_epoch':time.time()}
    write_status(plan)
    cmd=[sys.executable,str(ARCHIVE_HELPER),LABEL,*paths,'--project-relative','--preserve-known-xattrs','--min-free-gib=5.5']
    subprocess.run(cmd,cwd=BASE,check=True)
    verify=json.loads((ctrl/'verification.json').read_text())
    if not (verify.get('xz_integrity') and verify.get('member_hash_verification') and verify.get('full_restore')):
        raise RuntimeError('Full xz/member hash/restore proof failed; originals remain untouched')
    items=json.loads((ctrl/'source-manifest.json').read_text())['items']
    if len(items)!=len(sources): raise RuntimeError('Archive source inventory count mismatch')
    ab.apply_exact_mtimes(restore,items)
    for item in items:
        src=BASE/item['source']; rst=restore/item['member_root']
        ab.compare_tree(src,rst,item['manifest'])
        for row in item['manifest']:
            a=src if row['path']=='.' else src/row['path']; b=rst if row['path']=='.' else rst/row['path']
            sa=a.lstat();sb=b.lstat()
            if (sa.st_uid,sa.st_gid)!=(504,20) or (sb.st_uid,sb.st_gid)!=(504,20): raise RuntimeError(f'uid/gid mismatch: {a}')
            if getattr(sa,'st_flags',0) or getattr(sb,'st_flags',0): raise RuntimeError(f'nonzero flags: {a}')
    restored_roots=[restore/x['member_root'] for x in items]
    ab.verify_acl_flags(sources+restored_roots)
    lsof_after=ab.lsof_empty(sources)
    plan.update(state='archive_and_full_restore_verified',archive=str((ctrl/(LABEL+'.tar.xz')).relative_to(BASE)),
                archive_sha256=digest(ctrl/(LABEL+'.tar.xz')),archive_bytes=(ctrl/(LABEL+'.tar.xz')).stat().st_size,
                verified_member_count=verify['member_count'],xz_integrity=True,all_member_hashes=True,
                exact_nanosecond_mtime_reapplied=True,independent_type_mode_uid_gid_sha256_xattr_comparison=True,
                lsof_after_restore=lsof_after,restored_root_count=len(restored_roots),verification_completed_epoch=time.time())
    write_status(plan)
    for item in items:
        rel=Path(item['source']); src=BASE/item['source']; rst=restore/item['member_root']
        src_dst=DEPRECATED/'source'/rel; rst_dst=DEPRECATED/'restore'/rel
        if src_dst.exists() or src_dst.is_symlink() or rst_dst.exists() or rst_dst.is_symlink():
            raise RuntimeError(f'Destination appeared; refusing overwrite: {src_dst} / {rst_dst}')
        lsof_now=ab.lsof_empty([src])
        if lsof_now[0]['open_entries']: raise RuntimeError(f'New active consumer before move: {src}')
        before_src=migrate.manifest(src); before_rst=migrate.manifest(rst)
        ab.compare_tree(src,rst,item['manifest'])
        if src.lstat().st_dev!=BASE.stat().st_dev or rst.lstat().st_dev!=BASE.stat().st_dev: raise RuntimeError('Same-volume rename requirement failed')
        migrate.move(str(src),str(src_dst),LABEL+'-'+hashlib.sha256((item['source']+'-source').encode()).hexdigest()[:10])
        migrate.move(str(rst),str(rst_dst),LABEL+'-'+hashlib.sha256((item['source']+'-restore').encode()).hexdigest()[:10])
        ab.compare_tree(src_dst,rst_dst,item['manifest'])
        plan['moves'].append({'source':item['source'],'source_disposition':str(src_dst.relative_to(BASE)),
                              'restore_disposition':str(rst_dst.relative_to(BASE)),
                              'source_manifest_entries':len(before_src),'restore_manifest_entries':len(before_rst),
                              'same_volume':True,'source_restore_equal_after_move':True,'lsof_pre_move':lsof_now})
        plan.update(state='moving',moved_roots=len(plan['moves']),moved_bytes=sum(x.get('bytes',0) for i in items[:len(plan['moves'])] for x in i['manifest']))
        write_status(plan)
    plan.update(state='completed',moved_roots=len(plan['moves']),completed_epoch=time.time(),
                helper_metadata_outside_disposable_boundary=str(restore.relative_to(BASE)),
                final_disposition_boundary=str(DEPRECATED.relative_to(BASE)))
    write_status(plan)
    print(json.dumps({'state':'completed','label':LABEL,'roots':len(plan['moves']),'logical_bytes':logical,
                      'archive':plan['archive'],'archive_sha256':plan['archive_sha256'],
                      'disposition':str(DEPRECATED.relative_to(BASE)),'free_bytes':os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize},indent=2),flush=True)

if __name__=='__main__':main()
