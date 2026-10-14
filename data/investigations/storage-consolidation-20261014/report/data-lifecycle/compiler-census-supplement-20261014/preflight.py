#!/usr/bin/env python3
"""Read-only fresh lstat/metadata/liveness reconciliation for stage-8 census roots."""
import hashlib, importlib.util, json, os, stat, time
from pathlib import Path

BASE=Path('~/Documents/Dev/BalloonSpace')
R=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/compiler-census-supplement-20261014'
CENSUS=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/compiler-census-open-paths-stage8.json'
OWNERS=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-b-20261014/topic-ownership.json'
spec=importlib.util.spec_from_file_location('archive_batch',BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-b-20261014/archive_batch.py')
ab=importlib.util.module_from_spec(spec);spec.loader.exec_module(ab)

def attrs(p):
    return {k:{'bytes':len(v),'sha256':hashlib.sha256(v).hexdigest()} for k,v in sorted(ab.xattrs(p).items())}

def main():
    rows=json.loads(CENSUS.read_text())['remaining_roots']
    owners=json.loads(OWNERS.read_text())['owners']
    out=[]
    for row in rows:
        pkg=row['index_package']
        if pkg=='data/exports/svg-authoring-successor-20261013-r1': continue
        if owners.get(pkg,'B')=='A2': continue
        p=BASE/row['path']
        if not os.path.lexists(p): continue
        # Check every component without following links; helper .resolve() is only used after this proof.
        cur=BASE
        components=[]
        for part in Path(row['path']).parts:
            cur=cur/part; s=cur.lstat()
            if stat.S_ISLNK(s.st_mode): raise RuntimeError(f'Symlink in candidate path/ancestor: {cur} -> {os.readlink(cur)}')
            if cur!=p and not stat.S_ISDIR(s.st_mode): raise RuntimeError(f'Non-directory ancestor: {cur}')
            components.append({'path':str(cur.relative_to(BASE)),'mode':stat.S_IMODE(s.st_mode),'uid':s.st_uid,'gid':s.st_gid,'dev':s.st_dev,'inode':s.st_ino,'type':'dir' if stat.S_ISDIR(s.st_mode) else 'file'})
        m=ab.migrate.manifest(p)
        kinds={k:sum(e['type']==k for e in m) for k in ('dir','file','link','fifo','socket','character','block')}
        if any(e['uid']!=504 or e['gid']!=20 for e in m): raise RuntimeError(f'Unexpected uid/gid in {p}')
        if any('__deprecated' in Path(e['path']).parts for e in m): raise RuntimeError(f'Nested __deprecated must remain separately owned: {p}')
        xattrs=[]
        for e in m:
            q=p if e['path']=='.' else p/e['path']
            a=attrs(q)
            if a: xattrs.append({'path':e['path'],'attrs':a})
        out.append({'census_row':row,'path_lstat':components[-1],'ancestor_chain':components,
                    'fresh_realpath':str(p.resolve()),'manifest_sha256':hashlib.sha256(json.dumps(m,sort_keys=True,separators=(',',':')).encode()).hexdigest(),
                    'manifest_entries':len(m),'fresh_logical_bytes':sum(e.get('bytes',0) for e in m),'types':kinds,'xattrs':xattrs,
                    'lsof':'pending'})
    roots=[BASE/x['census_row']['path'] for x in out]
    # Two distinct tree snapshots may not contain one another.
    for i,a in enumerate(roots):
        for b in roots[i+1:]:
            if a==b or a in b.parents or b in a.parents: raise RuntimeError(f'Overlapping candidate roots: {a} / {b}')
    ab.verify_acl_flags(roots)
    lsof=ab.lsof_empty(roots)
    for r,l in zip(out,lsof): r['lsof']=l
    blob={'schema':1,'created_epoch':time.time(),'census_path':str(CENSUS.relative_to(BASE)),'census_count':len(rows),
          'selected_existing_count':len(out),'excluded_svg_rows':sum(r['index_package']=='data/exports/svg-authoring-successor-20261013-r1' and os.path.lexists(BASE/r['path']) for r in rows),
          'excluded_A2_rows':sum(owners.get(r['index_package'],'B')=='A2' and os.path.lexists(BASE/r['path']) for r in rows),
          'acl_flags':'PASS (zero ACLs and zero nonzero file flags)','lsof':'PASS (zero open entries under every exact candidate root)',
          'all_entries_uid_gid':'PASS (504:20)','records':out}
    dest=R/'fresh-preflight.json'
    if dest.exists(): raise RuntimeError(f'Refusing overwrite: {dest}')
    dest.write_text(json.dumps(blob,indent=2)+'\n')
    print(json.dumps({k:v for k,v in blob.items() if k!='records'}|{'path':str(dest.relative_to(BASE)),'fresh_logical_bytes':sum(x['fresh_logical_bytes'] for x in out),'manifest_entries':sum(x['manifest_entries'] for x in out)},indent=2))
if __name__=='__main__':main()
