#!/usr/bin/env python3
"""Fresh 498-root compiler census closure through the canonical resolver."""
from pathlib import Path
import os,json,sys,stat,time,hashlib

BASE=Path('~/Documents/Dev/BalloonSpace')
ROOT=BASE/'data/investigations/storage-consolidation-20261014'
OUT=BASE/'data/investigations/storage-consolidation-20261014/report/final-hot-storage-audit'
PLAN=ROOT/'report/data-lifecycle/export-cache-lifecycle-20261014/compiler-output-batch-plan.json'
RESOLVER=ROOT/'resolve_legacy_path.py'

def main():
    start=time.time()
    plan=json.loads(PLAN.read_text())
    assert len(plan['items'])==498
    # Load canonical lookup indices once, while still executing the actual resolver logic.
    sys.path.insert(0,str(ROOT))
    import resolve_legacy_path as resolver
    cache_paths={
      (ROOT/'archive-recovery-index.json').resolve(),
      (ROOT/'worktree-lifecycle/lifecycle-plan.json').resolve(),
      (ROOT/'root/duplicate-export-verification.json').resolve(),
      (ROOT/'migration-ledger.json').resolve(),
      (ROOT/'git/worktree-relocation-map.json').resolve(),
    }
    original_read_text=Path.read_text
    cache={}
    for p in cache_paths:
        if p.is_file():cache[p]=original_read_text(p)
    def cached_read_text(self,*args,**kwargs):
        rp=self.resolve()
        if rp in cache:return cache[rp]
        return original_read_text(self,*args,**kwargs)
    Path.read_text=cached_read_text
    rows=[]
    for item in plan['items']:
        original=item['path']; p=BASE/original
        try:s=p.lstat(); direct={'exists':True,'kind':'symlink' if stat.S_ISLNK(s.st_mode) else 'directory' if stat.S_ISDIR(s.st_mode) else 'regular' if stat.S_ISREG(s.st_mode) else 'special','size':s.st_size,'mode':stat.S_IMODE(s.st_mode),'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'dev':s.st_dev,'inode':s.st_ino}
        except FileNotFoundError:direct={'exists':False}
        resolution=resolver.resolve(original)
        resolved_path=resolution.get('path')
        resolved_lstat=None
        if resolved_path:
            q=Path(resolved_path)
            try:q.relative_to(BASE)
            except ValueError:q=None
            if q is not None:
                try:
                    z=q.lstat();resolved_lstat={'exists':True,'kind':'symlink' if stat.S_ISLNK(z.st_mode) else 'directory' if stat.S_ISDIR(z.st_mode) else 'regular' if stat.S_ISREG(z.st_mode) else 'special','size':z.st_size,'mode':stat.S_IMODE(z.st_mode),'uid':z.st_uid,'gid':z.st_gid,'mtime_ns':z.st_mtime_ns,'dev':z.st_dev,'inode':z.st_ino}
                except FileNotFoundError:resolved_lstat={'exists':False}
            else:resolved_lstat={'outside_project_not_statted':True}
        archive_lstat=None
        if resolution.get('archive'):
            q=Path(resolution['archive'])
            try:q.relative_to(BASE)
            except ValueError:q=None
            if q is not None:
                try:
                    z=q.lstat();archive_lstat={'exists':True,'kind':'symlink' if stat.S_ISLNK(z.st_mode) else 'regular' if stat.S_ISREG(z.st_mode) else 'other','size':z.st_size,'mtime_ns':z.st_mtime_ns,'dev':z.st_dev,'inode':z.st_ino}
                except FileNotFoundError:archive_lstat={'exists':False}
        if direct['exists']:status='original-path-still-present'
        elif resolution.get('kind','').startswith('verified_cold') or resolution.get('kind','').startswith('verified_recompressed'):
            status='resolved-to-cold-carrier' if archive_lstat and archive_lstat.get('exists') else 'cold-carrier-indexed-but-missing'
        elif resolution.get('kind')=='retained_duplicate':status='resolved-to-retained-duplicate'
        elif resolution.get('kind')=='disposable_or_rebuildable':status='resolved-to-root-deprecated-present' if resolved_lstat and resolved_lstat.get('exists') else 'resolved-to-root-deprecated-absent'
        elif resolution.get('kind')=='conserved_registered_worktree':status='resolved-to-protected-worktree-not-statted'
        elif resolution.get('kind')=='current_path':status='resolved-current-path-present' if resolved_lstat and resolved_lstat.get('exists') else 'resolved-current-path-missing'
        else:status='unclassified-resolver-result'
        rows.append({'original_path':original,'original_item_state_at_plan':item.get('state'),'original_path_nofollow':direct,'resolver':resolution,'resolved_target_nofollow':resolved_lstat,'archive_carrier_nofollow':archive_lstat,'closure_status':status})
    Path.read_text=original_read_text
    counts={}
    for x in rows:counts[x['closure_status']]=counts.get(x['closure_status'],0)+1
    errors=[x for x in rows if x['closure_status'] in {'cold-carrier-indexed-but-missing','resolved-current-path-missing','unclassified-resolver-result'}]
    result={'schema':1,'started_epoch':start,'completed_epoch':time.time(),'plan':'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-lifecycle-20261014/compiler-output-batch-plan.json','plan_sha256':hashlib.sha256(PLAN.read_bytes()).hexdigest(),'plan_item_count':len(plan['items']),'current_direct_original_paths':sum(x['original_path_nofollow']['exists'] for x in rows),'resolver_counts':counts,'unresolved_or_stale_target_count':len(errors),'lookup_indices':{str(p.relative_to(BASE)):hashlib.sha256(original_read_text(p).encode()).hexdigest() for p in cache_paths if p.is_file()},'archive_payloads_hashed':False,'items':rows}
    (OUT/'compiler-census-closure.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps({k:v for k,v in result.items() if k!='items'},indent=2))
    print('unresolved_examples='+json.dumps(errors[:30],ensure_ascii=False))
if __name__=='__main__':main()
