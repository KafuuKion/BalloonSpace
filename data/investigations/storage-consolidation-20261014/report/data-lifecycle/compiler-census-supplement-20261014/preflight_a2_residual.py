#!/usr/bin/env python3
"""Read-only lstat and metadata census of non-assigned mixed leaves in A2-owned topics."""
import hashlib,importlib.util,json,os,stat,time
from pathlib import Path

BASE=Path('~/Documents/Dev/BalloonSpace')
R=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/compiler-census-supplement-20261014'
DLC=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle'
CENSUS=DLC/'compiler-census-open-paths-stage8.json'
A2=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-a2-20261014'
OWNERS=BASE/'data/investigations/storage-consolidation-20261014/report/data-lifecycle/export-cache-b-20261014/topic-ownership.json'
spec=importlib.util.spec_from_file_location('archive_batch',DLC/'export-cache-b-20261014/archive_batch.py')
ab=importlib.util.module_from_spec(spec);spec.loader.exec_module(ab)

def attrs(p):
    return {k:{'bytes':len(v),'sha256':hashlib.sha256(v).hexdigest()} for k,v in sorted(ab.xattrs(p).items())}

def main():
    rows=json.loads(CENSUS.read_text())['remaining_roots']
    owners=json.loads(OWNERS.read_text())['owners']
    a2audit=json.loads((A2/'final-source-path-audit.json').read_text())
    a2assigned={x['original_candidate_path'] for x in a2audit['paths']}
    classification=json.loads((A2/'candidate-classification.json').read_text())
    crosswalk=json.loads((DLC/'export-cache-lifecycle-20261014/source-provenance-crosswalk.json').read_text())
    cw={x['candidate_path']:x for x in crosswalk['items']}
    out=[]
    for row in rows:
        pkg=row['index_package']; p=BASE/row['path']
        if pkg=='data/exports/svg-authoring-successor-20261013-r1': continue
        if owners.get(pkg,'B')!='A2': continue
        if row['path'] in a2assigned:
            if os.path.lexists(p): raise RuntimeError(f'A2 exact-assignment original path unexpectedly exists: {p}')
            continue
        if not os.path.lexists(p): continue
        cur=BASE; chain=[]
        for part in Path(row['path']).parts:
            cur=cur/part; s=cur.lstat()
            if stat.S_ISLNK(s.st_mode): raise RuntimeError(f'Symlink candidate path/ancestor: {cur} -> {os.readlink(cur)}')
            if cur!=p and not stat.S_ISDIR(s.st_mode): raise RuntimeError(f'Non-directory ancestor: {cur}')
            chain.append({'path':str(cur.relative_to(BASE)),'mode':stat.S_IMODE(s.st_mode),'uid':s.st_uid,'gid':s.st_gid,'dev':s.st_dev,'inode':s.st_ino,'type':'dir' if stat.S_ISDIR(s.st_mode) else 'file'})
        m=ab.migrate.manifest(p)
        kinds={k:sum(e['type']==k for e in m) for k in ('dir','file','link','fifo','socket','character','block')}
        if any((e['uid'],e['gid'])!=(504,20) for e in m): raise RuntimeError(f'Unexpected owner in {p}')
        if any('__deprecated' in Path(e['path']).parts for e in m): raise RuntimeError(f'Nested owner boundary in {p}')
        x=[]
        for e in m:
            q=p if e['path']=='.' else p/e['path']; a=attrs(q)
            if a:x.append({'path':e['path'],'attrs':a})
        out.append({'census_row':row,'path_lstat':chain[-1],'ancestor_chain':chain,'fresh_realpath':str(p.resolve()),
                    'manifest_sha256':hashlib.sha256(json.dumps(m,sort_keys=True,separators=(',',':')).encode()).hexdigest(),
                    'manifest_entries':len(m),'fresh_logical_bytes':sum(e.get('bytes',0) for e in m),'types':kinds,'xattrs':x,
                    'crosswalk_context':cw.get(row['path']),'disposition_class':'valuable cold mixed build/test evidence; not cache-only; no rebuildability claim; retain full root'} )
    roots=[BASE/x['census_row']['path'] for x in out]
    if len(roots)!=50: raise RuntimeError(f'Expected 50 exact residual A2-topic leaves at this fresh census; got {len(roots)}')
    for i,a in enumerate(roots):
        for b in roots[i+1:]:
            if a==b or a in b.parents or b in a.parents: raise RuntimeError(f'Overlapping roots: {a} / {b}')
    ab.verify_acl_flags(roots)
    lsof=ab.lsof_empty(roots)
    for r,l in zip(out,lsof):r['lsof']=l
    blob={'schema':1,'created_epoch':time.time(),'census':str(CENSUS.relative_to(BASE)),'census_count':len(rows),
          'a2_completion':str((A2/'completion.json').relative_to(BASE)),
          'a2_completion_sha256':hashlib.sha256((A2/'completion.json').read_bytes()).hexdigest(),
          'a2_final_source_audit':str((A2/'final-source-path-audit.json').relative_to(BASE)),
          'a2_final_source_audit_sha256':hashlib.sha256((A2/'final-source-path-audit.json').read_bytes()).hexdigest(),
          'a2_assigned_paths':len(a2assigned),'exact_a2_paths_still_present':0,
          'residual_rows':len(out),'lsof':'PASS (zero open entries under each exact root)',
          'acl_flags':'PASS (zero ACLs and zero nonzero file flags)','owner':'PASS (all 504:20)',
          'xattr_names':sorted({n for r in out for e in r['xattrs'] for n in e['attrs']}),
          'logical_bytes':sum(r['fresh_logical_bytes'] for r in out),'manifest_entries':sum(r['manifest_entries'] for r in out),'records':out}
    dest=R/'fresh-preflight-a2-residual.json'
    if dest.exists():raise RuntimeError(f'Refusing overwrite: {dest}')
    dest.write_text(json.dumps(blob,indent=2)+'\n')
    print(json.dumps({k:v for k,v in blob.items() if k!='records'}|{'path':str(dest.relative_to(BASE))},indent=2))
if __name__=='__main__':main()
