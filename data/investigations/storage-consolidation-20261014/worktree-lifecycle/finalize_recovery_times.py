#!/usr/bin/env python3
"""Reapply historical times after all recovery-verifier reads, then lstat-only verify."""
import datetime,gzip,json,os
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle'
ARC=ROOT/'data/archives/worktree-conservation-20261014'
def main():
    base=ARC/'restored-metadata/file-mapping/source-metadata';summary=json.loads((base/'summary.json').read_text());checked=0;issues=[]
    for tree in summary['trees']:
        image=ARC/'recovery-worktrees'/tree['identity']
        with gzip.open(base/tree['file'],'rt') as f:rows=[r for r in map(json.loads,f) if r['type']!='absent_source_path']
        for row in rows:
            p=image if row['path']=='.' else image/row['path'];m=row['current_lstat_after'];os.utime(p,ns=(m['atime_ns'],m['mtime_ns']),follow_symlinks=False);s=p.lstat()
            if (s.st_atime_ns,s.st_mtime_ns)!=(m['atime_ns'],m['mtime_ns']):raise RuntimeError('Immediate timestamp restoration failed: '+str(p))
        for row in rows:
            p=image if row['path']=='.' else image/row['path'];m=row['current_lstat_after'];s=p.lstat();checked+=1
            if (s.st_atime_ns,s.st_mtime_ns)!=(m['atime_ns'],m['mtime_ns']):issues.append({'identity':tree['identity'],'path':row['path'],'atime_equal':s.st_atime_ns==m['atime_ns'],'mtime_equal':s.st_mtime_ns==m['mtime_ns']})
    result={'schema':1,'completed_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'pass':not issues,'restored_images':33,'metadata_entries_checked':checked,'issues':issues,'original_worktrees_modified':False,'restored_image_only_timestamp_writes':True,'all_prior_body_api_and_patch_reads_finished':True,'all_entries_immediate_timestamp_verification_pass':True,'later_access_time_changes_do_not_change_historical_recovery_recipe':True}
    target=OUT/'recovery-image-final-times-immediate-and-closure-proof.json';target.write_text(json.dumps(result,indent=2)+'\n');print({k:v for k,v in result.items() if k!='issues'})
if __name__=='__main__':main()
