#!/usr/bin/env python3
"""No-follow lstat-only timestamp check for all restored recovery images.

Reads archived metadata maps and calls lstat on image paths only. It never opens
image file bodies, xattrs, ACLs, native Git state, or any original worktree.
Run only after the image owner finishes the final timestamp repair.
"""
import gzip,hashlib,json,os,stat,time
from pathlib import Path

ROOT=Path('~/Documents/Dev/BalloonSpace')
ARC=ROOT/'data/archives/worktree-conservation-20261014'
MAPS=ARC/'restored-metadata/file-mapping/source-metadata'
REPORTS=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/recovery-images'
DEST=ARC/'recovery-worktrees'
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle/recovery-image-review/final-times-after-patches.json'

def digest(p):
    h=hashlib.sha256()
    with open(p,'rb') as f:
        for b in iter(lambda:f.read(1024*1024),b''):h.update(b)
    return h.hexdigest()
def ns(st,key):
    return getattr(st,key+'_ns',int(getattr(st,key)*1_000_000_000))

def main():
    results=[]; mismatches=[]; missing=unexpected=0; total=0; map_hashes={}
    construction=sorted(REPORTS.glob('*-construction.json'))
    if len(construction)!=33:raise RuntimeError(f'expected 33 completed images, found {len(construction)}')
    for report_path in construction:
        c=json.loads(report_path.read_text()); ident=c['identity']; image=Path(c['recovery_worktree'])
        if image!=DEST/ident:raise RuntimeError(f'unexpected image root for {ident}')
        mp=MAPS/f'{ident}-metadata.jsonl.gz'; map_hashes[ident]=digest(mp)
        checked=0; image_missing=0; image_unexpected=0; image_time_mismatches=0
        with gzip.open(mp,'rt',encoding='utf-8') as f:
            for line in f:
                row=json.loads(line); rel=row['path']; kind=row['type']; total+=1; checked+=1
                target=image if rel=='.' else image/rel
                if kind=='absent_source_path':
                    try: os.lstat(target)
                    except FileNotFoundError: continue
                    except OSError as e:
                        mismatches.append({'identity':ident,'path':rel,'kind':'absent_lstat_error','error':e.errno})
                        image_time_mismatches+=1; continue
                    unexpected+=1; image_unexpected+=1
                    mismatches.append({'identity':ident,'path':rel,'kind':'expected_absent_but_present'})
                    image_time_mismatches+=1; continue
                pin=row.get('current_lstat_after') or {}
                try: st=os.lstat(target)
                except FileNotFoundError:
                    missing+=1; image_missing+=1
                    mismatches.append({'identity':ident,'path':rel,'kind':'expected_present_but_missing'})
                    image_time_mismatches+=1; continue
                except OSError as e:
                    mismatches.append({'identity':ident,'path':rel,'kind':'lstat_error','error':e.errno})
                    image_time_mismatches+=1; continue
                exp_a=pin.get('atime_ns'); exp_m=pin.get('mtime_ns')
                got_a=ns(st,'st_atime'); got_m=ns(st,'st_mtime')
                if got_a!=exp_a or got_m!=exp_m:
                    image_time_mismatches+=1
                    if len(mismatches)<1000:
                        mismatches.append({'identity':ident,'path':rel,'kind':'timestamp_mismatch',
                            'expected_atime_ns':exp_a,'actual_atime_ns':got_a,
                            'expected_mtime_ns':exp_m,'actual_mtime_ns':got_m,
                            'atime_equal':got_a==exp_a,'mtime_equal':got_m==exp_m})
        results.append({'identity':ident,'metadata_rows_lstat_checked':checked,'missing_expected_paths':image_missing,
          'unexpected_present_absences':image_unexpected,'timestamp_mismatch_paths':image_time_mismatches,'metadata_map_sha256':map_hashes[ident]})
    result={'schema':1,'checked_utc':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()),
      'images_checked':len(results),'metadata_entries_checked':total,'per_image':results,
      'missing_expected_paths':missing,'unexpected_present_absences':unexpected,
      'timestamp_mismatch_paths':sum(x['timestamp_mismatch_paths'] for x in results),
      'issues_sample':mismatches,'archived_metadata_map_sha256':map_hashes,
      'method':'os.lstat only; no image bodies, xattrs, ACLs, native Git commands, or original worktrees read.',
      'pass':not mismatches and sum(x['timestamp_mismatch_paths'] for x in results)==0}
    OUT.write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps({'pass':result['pass'],'images_checked':result['images_checked'],'metadata_entries_checked':total,
      'timestamp_mismatches':result['timestamp_mismatch_paths'],'missing':missing,'unexpected_absent_present':unexpected,
      'output':str(OUT),'sha256':digest(OUT)}))
if __name__=='__main__':main()
