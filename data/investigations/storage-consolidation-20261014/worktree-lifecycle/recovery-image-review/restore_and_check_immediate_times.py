#!/usr/bin/env python3
"""Restore archived atime/mtime to present recovered image paths only.

For each present metadata row the only image mutation is os.utime with
follow_symlinks=False, followed immediately by os.lstat of the same path.
Absent archived paths are lstat-checked but never written.
"""
import gzip,hashlib,json,os,stat,time
from pathlib import Path

ROOT=Path('~/Documents/Dev/BalloonSpace')
ARC=ROOT/'data/archives/worktree-conservation-20261014'
MAPS=ARC/'restored-metadata/file-mapping/source-metadata'
REPORTS=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/recovery-images'
DEST=ARC/'recovery-worktrees'
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/recovery-image-review/independent-immediate-times-proof.json'

def ns(st,key): return getattr(st,key+'_ns',int(getattr(st,key)*1_000_000_000))
def main():
    reports=sorted(REPORTS.glob('*-construction.json'))
    if len(reports)!=33: raise RuntimeError(f'Expected 33 completed images; found {len(reports)}')
    total_present=total_absent=utime_calls=passed=0; mismatches=[]; per_image=[]; maps={}
    for rp in reports:
        c=json.loads(rp.read_text()); ident=c['identity']; image=Path(c['recovery_worktree'])
        if image!=DEST/ident: raise RuntimeError(f'Unexpected image root: {image}')
        mp=MAPS/f'{ident}-metadata.jsonl.gz'; h=hashlib.sha256(mp.read_bytes()).hexdigest(); maps[ident]=h
        pic={'identity':ident,'present_rows':0,'absent_rows':0,'utime_calls':0,'immediate_time_matches':0,'issues':0}
        with gzip.open(mp,'rt',encoding='utf-8') as f:
            for line in f:
                row=json.loads(line); rel=row['path']; kind=row['type']; path=image if rel=='.' else image/rel
                if kind=='absent_source_path':
                    total_absent+=1;pic['absent_rows']+=1
                    try: os.lstat(path)
                    except FileNotFoundError: continue
                    except OSError as e:
                        pic['issues']+=1
                        if len(mismatches)<1000:mismatches.append({'identity':ident,'path':rel,'error':'absent lstat failed','errno':e.errno})
                        continue
                    pic['issues']+=1
                    if len(mismatches)<1000:mismatches.append({'identity':ident,'path':rel,'error':'archived absent path exists'})
                    continue
                expected=row.get('current_lstat_after') or {}
                atime=expected.get('atime_ns');mtime=expected.get('mtime_ns')
                if atime is None or mtime is None:
                    pic['issues']+=1
                    if len(mismatches)<1000:mismatches.append({'identity':ident,'path':rel,'error':'archive lacks exact atime/mtime'})
                    continue
                total_present+=1;pic['present_rows']+=1
                try:
                    os.utime(path,ns=(int(atime),int(mtime)),follow_symlinks=False)
                    utime_calls+=1;pic['utime_calls']+=1
                except OSError as e:
                    pic['issues']+=1
                    if len(mismatches)<1000:mismatches.append({'identity':ident,'path':rel,'error':'utime failed','errno':e.errno})
                try:
                    # This lstat immediately follows utime on this same path.
                    actual=os.lstat(path)
                    aa=ns(actual,'st_atime');mm=ns(actual,'st_mtime')
                    if aa==atime and mm==mtime:
                        passed+=1;pic['immediate_time_matches']+=1
                    else:
                        pic['issues']+=1
                        if len(mismatches)<1000:mismatches.append({'identity':ident,'path':rel,'error':'immediate lstat timestamp mismatch',
                            'expected_atime_ns':atime,'actual_atime_ns':aa,'expected_mtime_ns':mtime,'actual_mtime_ns':mm})
                except OSError as e:
                    pic['issues']+=1
                    if len(mismatches)<1000:mismatches.append({'identity':ident,'path':rel,'error':'immediate lstat failed','errno':e.errno})
        per_image.append(pic)
        print(json.dumps({'identity':ident,'present':pic['present_rows'],'absent':pic['absent_rows'],'utime':pic['utime_calls'],'matches':pic['immediate_time_matches'],'issues':pic['issues']}),flush=True)
    result={'schema':1,'completed_utc':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()),
      'images':len(per_image),'present_metadata_rows':total_present,'archived_absent_rows':total_absent,
      'utime_calls':utime_calls,'immediate_lstat_timestamp_matches':passed,
      'issues_count':sum(x['issues'] for x in per_image),'issues_sample':mismatches,
      'per_image':per_image,'metadata_map_sha256':maps,
      'image_write_scope':'Only archived present-path atime/mtime via os.utime(...,follow_symlinks=False); each call immediately followed by os.lstat of that path. Absent paths were lstat-checked and never written.',
      'original_worktrees_modified':False,'image_bodies_xattrs_acls_or_git_state_read':False,
      'pass':len(per_image)==33 and total_present==471910 and utime_calls==471910 and passed==471910 and total_absent==25100 and not mismatches}
    OUT.write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps({'pass':result['pass'],'present':total_present,'absent':total_absent,'utime':utime_calls,'matches':passed,'issues':result['issues_count'],'output':str(OUT),'sha256':hashlib.sha256(OUT.read_bytes()).hexdigest()}),flush=True)
if __name__=='__main__':main()
