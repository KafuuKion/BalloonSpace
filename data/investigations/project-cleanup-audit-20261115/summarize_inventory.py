#!/usr/bin/env python3
"""Consolidate the read-only scans; do not touch scanned payloads."""
import collections,csv,json,os,pathlib
p=pathlib.Path(__file__).resolve().parent;main=str(p.parents[2]);rows={}
names=['project-scan','external-scan','external-extra-scan','external-supplement-scan','codex-additional-scan']
scan_reports=[]
for name in names:
    report=json.loads((p/(name+'.json')).read_text());scan_reports.append(report)
    for line in (p/(name+'.ndjson')).open():
        r=json.loads(line)
        if r['kind']=='directory':continue
        path=os.path.normpath(os.path.join(r['root'],r['path']))
        rows[path]=r
def family(path):
    if path==main or path.startswith(main+'/'):return 'main_checkout'
    if '/Documents/Codex/' in path:return 'codex_carriers'
    if '/.codex/worktrees/' in path:return 'codex_external_worktrees'
    if '/.gemini/antigravity/worktrees/BalloonSpace/' in path:return 'gemini_worktree'
    if '/Library/Application Support/' in path:return 'user_application_state'
    if '/.Trash/' in path:return 'project_trash_batches'
    if path.startswith('/private/tmp/'):return 'project_temporary_files'
    return 'other_related'
groups=collections.defaultdict(lambda:{'files':0,'logical_bytes':0,'allocated_path_bytes':0,'allocated_unique_inode_bytes':0})
seen=set();total=collections.Counter();apps=collections.defaultdict(lambda:[0,0,0]);extensions=collections.defaultdict(lambda:[0,0])
for path,r in rows.items():
    key=family(path);g=groups[key];g['files']+=r['kind']=='file';g['logical_bytes']+=r['logical_bytes'];g['allocated_path_bytes']+=r['allocated_bytes']
    inode=(r['device'],r['inode'])
    if inode not in seen:g['allocated_unique_inode_bytes']+=r['allocated_bytes'];seen.add(inode)
    parts=pathlib.Path(path).parts
    for i,part in enumerate(parts):
        if part.endswith('.app'):
            app=str(pathlib.Path(*parts[:i+1]));a=apps[app];a[0]+=r['logical_bytes'];a[1]+=r['allocated_bytes'];a[2]+=1;break
    if path.startswith(main+'/data/investigations/'):
        ext=pathlib.Path(path).suffix.lower() or '(none)';extensions[ext][0]+=r['allocated_bytes'];extensions[ext][1]+=1
for g in groups.values():
    for k in ['files','logical_bytes','allocated_path_bytes','allocated_unique_inode_bytes']:total[k]+=g[k]
all_roots=sorted({r for report in scan_reports for r in report['selected_roots']},key=lambda x:(len(pathlib.Path(x).parts),x))
effective=[]
for root in all_roots:
    if not any(root==x or root.startswith(x+'/') for x in effective):effective.append(root)
root_rows=[]
for root in effective:
    vals=[r for path,r in rows.items() if path==root or path.startswith(root+'/')]
    root_rows.append({'path':root,'category':family(root+'/__root_marker__'),'files':sum(r['kind']=='file' for r in vals),'logical_bytes':sum(r['logical_bytes'] for r in vals),'allocated_bytes':sum(r['allocated_bytes'] for r in vals)})
with (p/'location-inventory.csv').open('w') as f:
    w=csv.DictWriter(f,fieldnames=['path','category','files','logical_bytes','allocated_bytes']);w.writeheader();w.writerows(root_rows)
with (p/'app-inventory.csv').open('w') as f:
    w=csv.writer(f);w.writerow(['path','logical_bytes','allocated_bytes','files'])
    for path,v in sorted(apps.items()):w.writerow([path,*v])
summary={'method':'Four metadata passes merged by absolute path; supplemental parents replace overlapping child counts; hardlinks deduplicated by device/inode; symlinks not followed; directory metadata excluded.',
 'complete':all(r['complete'] for r in scan_reports),'errors':[e for r in scan_reports for e in r['errors']],
 'scan_start':min(r['started_at'] for r in scan_reports),'scan_end':max(r['finished_at'] for r in scan_reports),
 'roots_after_overlap_removal':len(effective),'totals':dict(total),'locations':dict(groups),'application_count':len(apps),
 'main_investigation_extensions':[{'extension':k,'allocated_bytes':v[0],'files':v[1]} for k,v in sorted(extensions.items(),key=lambda x:-x[1][0])],
 'new_audit_output_excluded_from_historical_inventory':str(p),'physical_space_note':'APFS clone/snapshot sharing is not exposed by lstat. Allocated file bytes are not a promise of physical reclamation.'}
(p/'audit-summary.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({k:v for k,v in summary.items() if k in ['totals','locations','application_count','complete','roots_after_overlap_removal']},ensure_ascii=False))
