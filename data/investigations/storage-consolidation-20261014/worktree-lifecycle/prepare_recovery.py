#!/usr/bin/env python3
"""Prepare deduplicated recovery content identities without materializing bodies."""
import datetime, gzip, hashlib, json
from pathlib import Path

ROOT = Path('~/Documents/Dev/BalloonSpace')
OUT = ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle'

def main():
    imported = {}
    for line in (OUT/'isolated-bundle-object-metadata.txt').read_text().splitlines():
        oid, kind, size = line.split(); imported[oid] = (kind, int(size))
    hashes = json.loads((OUT/'file-mapping/source-hashes/summary.json').read_text())
    if hashes['blocker_count'] or hashes['clean_blob_mismatch_count']:
        raise RuntimeError('Source hashes have unresolved blockers.')
    contents = {}; occurrences = {}; absent = 0; links = 0
    for tree in hashes['inventory']:
        with gzip.open(OUT/'file-mapping/source-hashes'/tree['output_map'], 'rt') as f:
            for line in f:
                row = json.loads(line)
                if not row['source_after_lstat'].get('exists'): absent += 1; continue
                if row['source_after_lstat']['type'] == 'symlink': links += 1; continue
                if not row['raw_sha256']:
                    raise RuntimeError('Present mapped body lacks hash: '+row['path'])
                digest = row['raw_sha256']; oid = row['git_blob_sha1']; size = row['source_after_lstat']['size_bytes']
                available = imported.get(oid) == ('blob', size)
                if row['classification'] == 'clean_tracked_present_object' and not available:
                    raise RuntimeError('Clean source blob is unavailable in verified bundle: '+oid)
                candidate = {'sha256':digest, 'git_blob_sha1':oid, 'bytes':size,
                    'source':'verified-shared-bundle' if available else 'unique-value-archive',
                    'representative':{'identity':tree['identity'], 'root':tree['path'], 'path':row['path']},
                    'source_occurrences':0, 'value_path_occurrences':0, 'classifications':[]}
                existing = contents.setdefault(digest, candidate)
                if (existing['git_blob_sha1'],existing['bytes']) != (oid,size): raise RuntimeError('Identity collision.')
                existing['source_occurrences'] += 1
                existing['value_path_occurrences'] += bool(row['needs_archive'])
                if row['classification'] not in existing['classifications']: existing['classifications'].append(row['classification'])
                occurrences[row['classification']] = occurrences.get(row['classification'],0)+1
    path = OUT/'recovery-content-plan.jsonl.gz'
    with gzip.open(path, 'xt', compresslevel=6) as f:
        for digest in sorted(contents): f.write(json.dumps(contents[digest],sort_keys=True,separators=(',',':'))+'\n')
    index_missing=[]; index_oids=set()
    maps = json.loads((OUT/'file-mapping/summary.json').read_text())
    for tree in maps['worktrees']:
        with gzip.open(OUT/'file-mapping'/tree['map_path'], 'rt') as f:
            for line in f:
                row=json.loads(line)
                for entry in row.get('index') or []:
                    oid=entry['object_id'];index_oids.add(oid)
                    if oid not in imported: index_missing.append({'identity':tree['identity'],'path':row['path'],'oid':oid})
    summary={'schema':'balloonspace-worktree-recovery-content-plan/v1',
        'completed_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),
        'body_materialization_started':False,'unique_contents':len(contents),'regular_file_occurrences':sum(occurrences.values()),
        'classifications':occurrences,'absent_path_records':absent,'symlink_occurrences':links,
        'bundle_pool_unique_contents':sum(x['source']=='verified-shared-bundle' for x in contents.values()),
        'bundle_pool_logical_bytes':sum(x['bytes'] for x in contents.values() if x['source']=='verified-shared-bundle'),
        'value_archive_unique_contents':sum(x['source']=='unique-value-archive' for x in contents.values()),
        'value_archive_logical_bytes':sum(x['bytes'] for x in contents.values() if x['source']=='unique-value-archive'),
        'index_unique_objects':len(index_oids),'index_objects_missing_from_bundle':index_missing,
        'content_plan_path':str(path.relative_to(ROOT)),'content_plan_sha256':hashlib.sha256(path.read_bytes()).hexdigest()}
    (OUT/'recovery-content-plan-summary.json').write_text(json.dumps(summary,indent=2)+'\n')
    print(json.dumps(summary))
if __name__=='__main__':main()
