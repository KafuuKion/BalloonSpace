#!/usr/bin/env python3
"""Preserve the exact completed Stage 10 plan and its two execution journals."""
import hashlib,importlib.util,json,os,subprocess,sys,time,stat
from pathlib import Path

BASE=Path('~/Documents/Dev/BalloonSpace')
REPORT=BASE/'data/investigations/storage-consolidation-20261014/report/forensic-stage10-execution'
ROOT=BASE/'data/investigations/storage-consolidation-20261014/root'
COMPLETION=ROOT/'release-reviewed-ready-stage10-20261014.completed.json'
PREFLIGHT=REPORT/'fresh-preflight.json'
STATUS=REPORT/'disposition.json'
LABEL='consolidation-stage10-action-records-20261014'
PATHS=['data/investigations/storage-consolidation-20261014/root/release-reviewed-ready-stage10-20261014.plan.json',
       'data/investigations/storage-consolidation-20261014/root/release-reviewed-ready-stage10-20261014.actions.jsonl',
       'data/investigations/storage-consolidation-20261014/root/release-reviewed-ready-stage10-20261014.disposable-directory-permissions.jsonl']
ARCHIVE_HELPER=ROOT/'archive_verified.py'
DEPRECATED=BASE/'__deprecated/forensic-stage10-reviewed-20261014'
spec=importlib.util.spec_from_file_location('ab',BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-b-20261014/archive_batch.py')
ab=importlib.util.module_from_spec(spec);spec.loader.exec_module(ab)
migrate=ab.migrate

def write_status(x):
    tmp=STATUS.with_suffix('.json.tmp');tmp.write_text(json.dumps(x,indent=2)+'\n');os.replace(tmp,STATUS)

def main():
    if STATUS.exists():raise RuntimeError(f'Refusing overwrite: {STATUS}')
    pre=json.loads(PREFLIGHT.read_text());completion=json.loads(COMPLETION.read_text())
    plan=BASE/PATHS[0];plan_sha=migrate.digest(plan)
    if completion.get('state')!='deleted-authorized-reviewed-exact-batch' or completion.get('plan_sha256')!=plan_sha or plan_sha!='c0c8f847a430a74e511fd97cc3cd299640ea3257e28d55a81d17577dfb2fdff4':
        raise RuntimeError('Plan/completion identity gate failed')
    if pre['expected_plan_sha256']!=plan_sha or pre['lsof']!='PASS, zero open file entries' or pre['acl_flags']!='PASS, zero ACLs and nonzero flags':
        raise RuntimeError('Preflight evidence gate failed')
    sources=[BASE/p for p in PATHS]
    for p,record in zip(sources,pre['candidate_paths']):
        if not p.is_file() or p.is_symlink():raise RuntimeError(f'Source absent or changed type: {p}')
        e=migrate.manifest(p)[0]
        if e['bytes']!=record['bytes'] or e['sha256']!=record['sha256'] or e['mtime_ns']!=record['mtime_ns']:
            raise RuntimeError(f'Source changed after preflight: {p}')
    ctrl=BASE/'data/archives'/LABEL;restore=ROOT/'restoration'/LABEL
    if any(os.path.lexists(p) for p in (ctrl,restore,DEPRECATED)):
        raise RuntimeError('Archive/restore/quarantine collision; refusing overwrite')
    logical=sum(x['bytes'] for x in pre['candidate_paths'])
    free=os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize;floor=int(5.5*1024**3)
    if free-2*logical<=floor:raise RuntimeError(f'Insufficient guarded free space: {free}, payload {logical}')
    ab.verify_acl_flags(sources)
    lsof=ab.lsof_empty(sources)
    if any(x['open_entries'] for x in lsof):raise RuntimeError('A source acquired an open-file consumer')
    state={'schema':1,'label':LABEL,'state':'capturing','candidate_count':3,'logical_bytes':logical,
           'paths':PATHS,'completion_receipt':str(COMPLETION.relative_to(BASE)),
           'completion_receipt_sha256':hashlib.sha256(COMPLETION.read_bytes()).hexdigest(),
           'verified_plan_sha256':plan_sha,'stage10_completion_plan_sha256':completion['plan_sha256'],
           'leave_small_request_and_completion_live':True,'free_before_capture_bytes':free,'reserve_floor_bytes':floor,
           'source_records':pre['candidate_paths'],'lsof_before':lsof,'moves':[],'started_epoch':time.time()}
    write_status(state)
    cmd=[sys.executable,str(ARCHIVE_HELPER),LABEL,*PATHS,'--project-relative','--preserve-known-xattrs','--min-free-gib=5.5']
    subprocess.run(cmd,cwd=BASE,check=True)
    verification=json.loads((ctrl/'verification.json').read_text())
    if not all(verification.get(k) for k in ('xz_integrity','member_hash_verification','full_restore')):
        raise RuntimeError('Archive proof failed; originals remain untouched')
    items=json.loads((ctrl/'source-manifest.json').read_text())['items']
    if len(items)!=3:raise RuntimeError('Archive does not contain exactly three source roots')
    ab.apply_exact_mtimes(restore,items)
    restored=[]
    for item,source in zip(items,sources):
        if item['source']!=str(source.relative_to(BASE)):raise RuntimeError('Archive item order/path mismatch')
        out=restore/item['member_root'];ab.compare_tree(source,out,item['manifest'])
        if len(item['manifest'])!=1:raise RuntimeError(f'Unexpected nested content in {source}')
        ss=source.lstat();rr=out.lstat()
        if (ss.st_uid,ss.st_gid)!=(504,20) or (rr.st_uid,rr.st_gid)!=(504,20):raise RuntimeError(f'uid/gid mismatch: {source}')
        if getattr(ss,'st_flags',0) or getattr(rr,'st_flags',0):raise RuntimeError(f'Nonzero file flags: {source}')
        restored.append(out)
    ab.verify_acl_flags(sources+restored)
    lsof_after=ab.lsof_empty(sources)
    state.update(state='archive_and_full_restore_verified',archive=str((ctrl/(LABEL+'.tar.xz')).relative_to(BASE)),
                 archive_sha256=migrate.digest(ctrl/(LABEL+'.tar.xz')),archive_bytes=(ctrl/(LABEL+'.tar.xz')).stat().st_size,
                 verification=verification,exact_nanosecond_mtime_reapplied=True,
                 independent_type_mode_uid_gid_sha256_xattr_comparison=True,lsof_after_restore=lsof_after,
                 restore_roots=3,verification_completed_epoch=time.time())
    write_status(state)
    for item,source,out,record in zip(items,sources,restored,pre['candidate_paths']):
        source_dest=DEPRECATED/'source'/Path(item['source']);restore_dest=DEPRECATED/'restore'/Path(item['source'])
        if os.path.lexists(source_dest) or os.path.lexists(restore_dest):raise RuntimeError(f'Destination collision: {source_dest}')
        live=ab.lsof_empty([source])
        if live[0]['open_entries']:raise RuntimeError(f'New active consumer: {source}')
        ab.compare_tree(source,out,item['manifest'])
        if source.lstat().st_dev!=BASE.stat().st_dev or out.lstat().st_dev!=BASE.stat().st_dev:raise RuntimeError('Same-volume move required')
        suffix=hashlib.sha256(item['source'].encode()).hexdigest()[:12]
        migrate.move(str(source),str(source_dest),LABEL+'-src-'+suffix)
        migrate.move(str(out),str(restore_dest),LABEL+'-restore-'+suffix)
        ab.compare_tree(source_dest,restore_dest,item['manifest'])
        state['moves'].append({'source':item['source'],'source_sha256':record['sha256'],'bytes':record['bytes'],
                               'source_quarantine':str(source_dest.relative_to(BASE)),
                               'restore_quarantine':str(restore_dest.relative_to(BASE)),
                               'same_volume':True,'postmove_source_restore_equal':True,'lsof_pre_move':live})
        state.update(state='moving',moved_roots=len(state['moves']))
        write_status(state)
    state.update(state='completed',moved_roots=3,completed_epoch=time.time(),
                 deprecated_boundary=str(DEPRECATED.relative_to(BASE)),deletion_count=0,physical_space_reclaimed_bytes=0,
                 helper_metadata_outside_disposable_boundary=str(restore.relative_to(BASE)))
    write_status(state)
    print(json.dumps({'state':'completed','label':LABEL,'archive':state['archive'],'sha256':state['archive_sha256'],
                      'archive_bytes':state['archive_bytes'],'logical_bytes':logical,'deprecated_boundary':state['deprecated_boundary'],
                      'free_bytes_after':os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize},indent=2),flush=True)

if __name__=='__main__':main()
