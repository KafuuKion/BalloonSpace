#!/usr/bin/env python3
"""Hash only same-size regular-file candidates in exact registered worktrees.

Reads the closed metadata-only coverage manifest. Reuses prior relocation SHA
receipts only when current device/inode/size/mtime identity still matches.
No symlink following; secret/signing paths are excluded before any open.
"""
from __future__ import annotations
import collections, gzip, hashlib, json, os, pathlib, re, sqlite3, stat, sys, time

REPO = pathlib.Path('~/Documents/Dev/BalloonSpace')
TOPIC = REPO / 'data/investigations/storage-consolidation-20261014'
COVERAGE = TOPIC / 'report/coverage'
OUT = TOPIC / 'report/duplicates'
DB = OUT / 'duplicate-census.sqlite'
SUMMARY = OUT / 'summary.json'
GROUPS = OUT / 'duplicate-groups.jsonl'
PRIOR = TOPIC / 'git'

CODE_EXT = {'.swift','.m','.mm','.h','.hpp','.c','.cc','.cpp','.py','.js','.jsx','.ts','.tsx','.sh','.rb','.go','.rs','.java','.kt','.plist','.entitlements'}
DOC_EXT = {'.md','.rst','.txt','.adoc'}
CACHE_PARTS = {'.build','build-cache','deriveddata','sourcepackages','checkouts','artifacts','__pycache__','node_modules','.cache','caches','swiftpm'}
BUILD_PARTS = {'build','products','debug','release','deriveddata'}
SECRET_NAME = re.compile(r'(^|[/_.-])(credential|credentials|secret|secrets|token|tokens|auth|private-key|signing)([/_.-]|$)', re.I)
SECRET_EXT = {'.key','.p8','.p12','.pfx','.mobileprovision','.provisionprofile','.pem'}

def secret_path(path: str) -> bool:
    parts = pathlib.PurePosixPath(path).parts
    low = [p.lower() for p in parts]
    if any(p in {'.aws','.codex','.ssh','keychain'} for p in low): return True
    if any(p == '.env' or p.startswith('.env.') or p.startswith('.env-') for p in low): return True
    if any(p in {'.netrc','.git-credentials','id_rsa','id_ed25519','id_ecdsa','id_dsa'} for p in low): return True
    if any(p == 'config' and i > 0 and low[i-1] == '.git' for i,p in enumerate(low)): return True
    if any(p == 'ai' and i > 0 and low[i-1] == '.git' for i,p in enumerate(low)): return True
    if any(SECRET_NAME.search(p) for p in low): return True
    name = low[-1] if low else ''
    return pathlib.PurePosixPath(name).suffix in SECRET_EXT

def category(path: str) -> str:
    parts = pathlib.PurePosixPath(path).parts
    low = [p.lower() for p in parts]
    suffix = pathlib.PurePosixPath(path).suffix.lower()
    if any(p in CACHE_PARTS for p in low): return 'cache'
    if any(p.endswith(('.app','.xcarchive','.dsym')) for p in low) or suffix in {'.o','.a','.dylib','.so','.swiftmodule','.swiftdoc','.metallib'}:
        return 'build_artifact'
    if suffix in CODE_EXT or any(p in {'sources','tests','scripts'} for p in low): return 'source'
    if suffix in DOC_EXT: return 'documentation'
    return 'project_artifact'

def sha_stable(full: pathlib.Path, rec: dict) -> tuple[str,str]:
    before = os.stat(full, follow_symlinks=False)
    if not stat.S_ISREG(before.st_mode): raise RuntimeError('type_changed')
    fields = (before.st_dev,before.st_ino,before.st_size,before.st_mtime_ns)
    expected = (rec['device'],rec['inode'],rec['size_bytes'],rec['mtime_ns'])
    if fields != expected: raise RuntimeError('identity_changed_before_open')
    flags = os.O_RDONLY | getattr(os,'O_NOFOLLOW',0)
    fd = os.open(full, flags)
    h = hashlib.sha256()
    try:
        opened = os.fstat(fd)
        if (opened.st_dev,opened.st_ino,opened.st_size,opened.st_mtime_ns) != expected:
            raise RuntimeError('identity_changed_on_open')
        while True:
            b = os.read(fd,1024*1024)
            if not b: break
            h.update(b)
        after_fd = os.fstat(fd)
    finally:
        os.close(fd)
    after = os.stat(full, follow_symlinks=False)
    if (after.st_dev,after.st_ino,after.st_size,after.st_mtime_ns) != expected or (after_fd.st_dev,after_fd.st_ino,after_fd.st_size,after_fd.st_mtime_ns) != expected:
        raise RuntimeError('identity_changed_during_hash')
    return h.hexdigest(),'current_sha256_stable_identity'

def main():
    OUT.mkdir(parents=True,exist_ok=True)
    cov = json.loads((COVERAGE/'coverage-summary.json').read_text())
    roots = {r['root_id']:r['path'] for r in cov['roots'] if r['root_id'] != 'main-project'}
    if not roots: raise SystemExit('no registered worktree roots in coverage')
    mappings = json.loads((TOPIC/'git/worktree-relocation-map.json').read_text())['mappings']
    dest_to_old = {m['destination']:pathlib.PurePosixPath(m['source']).name for m in mappings}

    db = sqlite3.connect(DB)
    db.executescript('''
      PRAGMA journal_mode=WAL;
      CREATE TABLE IF NOT EXISTS files(root_id TEXT,path TEXT,full_path TEXT,category TEXT,size INTEGER,allocated INTEGER,device INTEGER,inode INTEGER,mtime_ns INTEGER,nlink INTEGER,sha256 TEXT,sha_provenance TEXT,excluded_reason TEXT,PRIMARY KEY(root_id,path));
      CREATE INDEX IF NOT EXISTS files_size ON files(size);
      CREATE INDEX IF NOT EXISTS files_inode ON files(device,inode);
      CREATE TABLE IF NOT EXISTS groups(group_kind TEXT,group_key TEXT,size INTEGER,path_count INTEGER,distinct_inode_count INTEGER,category_counts_json TEXT,paths_json TEXT,sha_provenance TEXT,PRIMARY KEY(group_kind,group_key));
      CREATE TABLE IF NOT EXISTS candidates(size INTEGER PRIMARY KEY,path_count INTEGER,inode_count INTEGER);
    ''')
    db.execute('DELETE FROM files'); db.execute('DELETE FROM groups'); db.execute('DELETE FROM candidates')

    # Keep only exact registered worktree roots. Path metadata alone is ingested first.
    with gzip.open(COVERAGE/'entries.jsonl.gz','rt',encoding='utf-8') as f:
        batch=[]
        for line in f:
            e=json.loads(line)
            rid=e['root_id']
            if rid not in roots or e['type']!='regular_file': continue
            rel=e['path']
            why='secret_or_signing_path' if secret_path(rel) else None
            full=pathlib.Path(roots[rid])/rel
            batch.append((rid,rel,str(full),category(rel),e['size_bytes'],e['allocated_bytes_per_path'],e['device'],e['inode'],e['mtime_ns'],e['nlink'],None,None,why))
            if len(batch)>=10000:
                db.executemany('INSERT INTO files VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',batch); db.commit(); batch=[]
        if batch: db.executemany('INSERT INTO files VALUES (?,?,?,?,?,?,?,?,?,?,?,?,?)',batch); db.commit()

    # Prior relocation manifests are evidence only when current file identity matches.
    prior={}
    for root_id,root_path in roots.items():
        rel_to_map=pathlib.Path(root_path).relative_to(REPO).as_posix() if pathlib.Path(root_path).is_relative_to(REPO) else None
        old_name=dest_to_old.get(rel_to_map) if rel_to_map else None
        if not old_name: continue
        mf=PRIOR/old_name/'files-after.jsonl'
        if not mf.is_file(): continue
        with mf.open(encoding='utf-8') as f:
            for line in f:
                x=json.loads(line)
                if x.get('kind')!='file' or 'sha256' not in x: continue
                prior[(root_id,x['path'])]=(x['device'],x['inode'],x['size'],x['mtime_ns'],x['sha256'])
    cur=db.execute('SELECT root_id,path,size,device,inode,mtime_ns FROM files WHERE excluded_reason IS NULL')
    up=[]
    for rid,path,size,dev,ino,mt in cur:
        p=prior.get((rid,path))
        if p and p[:4]==(dev,ino,size,mt):
            up.append((p[4],'prior_full_manifest_identity_match',rid,path))
            if len(up)>=5000:
                db.executemany('UPDATE files SET sha256=?,sha_provenance=? WHERE root_id=? AND path=?',up);db.commit();up=[]
    if up: db.executemany('UPDATE files SET sha256=?,sha_provenance=? WHERE root_id=? AND path=?',up);db.commit()

    # Same-size groups with >=2 distinct inodes are the only content hash candidates.
    db.execute('''INSERT INTO candidates SELECT size,COUNT(*),COUNT(DISTINCT device||':'||inode) FROM files WHERE excluded_reason IS NULL GROUP BY size HAVING COUNT(DISTINCT device||':'||inode)>1''')
    db.commit()
    candidates=list(db.execute('SELECT size,path_count,inode_count FROM candidates ORDER BY size'))
    candidate_sizes={x[0] for x in candidates}
    if '--preflight' in sys.argv:
        preflight={'worktree_count':len(roots),'regular_file_paths':db.execute('SELECT COUNT(*) FROM files WHERE excluded_reason IS NULL').fetchone()[0],
          'candidate_size_groups':len(candidates),'candidate_paths':sum(x[1] for x in candidates),'candidate_distinct_inodes':sum(x[2] for x in candidates),
          'candidate_logical_bytes_per_path':sum(s*n for s,n,i in candidates),
          'candidate_unhashed_bytes':db.execute('SELECT SUM(size) FROM files WHERE excluded_reason IS NULL AND size IN (SELECT size FROM candidates) AND sha256 IS NULL').fetchone()[0] or 0,
          'prior_sha_reused_paths':db.execute("SELECT COUNT(*) FROM files WHERE sha_provenance='prior_full_manifest_identity_match'").fetchone()[0],
          'candidate_size_groups_top':[{'size':s,'path_count':n,'distinct_inode_count':i,'candidate_logical_bytes':s*n} for s,n,i in sorted(candidates,key=lambda x:(-x[0]*x[1],x[0]))[:100]]}
        (OUT/'preflight.json').write_text(json.dumps(preflight,indent=2)+'\n')
        db.close(); print(json.dumps(preflight,indent=2)); return
    # Hash missing members only; a matching old manifest SHA avoids rereading those bytes.
    rows=db.execute('SELECT root_id,path,full_path,size,device,inode,mtime_ns FROM files WHERE excluded_reason IS NULL AND size IN (SELECT size FROM candidates) AND sha256 IS NULL ORDER BY size,root_id,path')
    hashed=0; unstable=[]
    for rid,path,full,size,dev,ino,mt in rows:
        rec={'device':dev,'inode':ino,'size_bytes':size,'mtime_ns':mt}
        try: digest,prov=sha_stable(pathlib.Path(full),rec)
        except Exception as ex:
            unstable.append({'root_id':rid,'path':path,'size':size,'reason':str(ex)})
            db.execute('UPDATE files SET excluded_reason=? WHERE root_id=? AND path=?',(f'hash_unstable:{ex}',rid,path));continue
        db.execute('UPDATE files SET sha256=?,sha_provenance=? WHERE root_id=? AND path=?',(digest,prov,rid,path));hashed+=1
        if hashed%250==0: db.commit()
    db.commit()

    # Exact hardlinks are grouped by inode; content-identical distinct files by SHA-256.
    # A path is listed once in its strongest evidence group.
    inode_rows=list(db.execute('SELECT device,inode,MIN(size),COUNT(*) FROM files WHERE excluded_reason IS NULL GROUP BY device,inode HAVING COUNT(*)>1'))
    for dev,ino,size,n in inode_rows:
        paths=[]; cats=collections.Counter()
        for rid,path,cat,allocated in db.execute('SELECT root_id,path,category,allocated FROM files WHERE device=? AND inode=? AND excluded_reason IS NULL ORDER BY root_id,path',(dev,ino)):
            paths.append({'root_id':rid,'path':path,'allocated_bytes_per_path':allocated,'category':cat});cats[cat]+=1
        db.execute('INSERT OR REPLACE INTO groups VALUES (?,?,?,?,?,?,?,?)',('same_inode',f'{dev}:{ino}',size,n,1,json.dumps(dict(cats),sort_keys=True),json.dumps(paths,ensure_ascii=False,separators=(',',':')),'filesystem_identity'))
    hashes=db.execute('SELECT sha256,MIN(size),COUNT(*),COUNT(DISTINCT device||":"||inode) FROM files WHERE excluded_reason IS NULL AND sha256 IS NOT NULL GROUP BY sha256 HAVING COUNT(*)>1 AND COUNT(DISTINCT device||":"||inode)>1 ORDER BY MIN(size),sha256')
    with GROUPS.open('w',encoding='utf-8') as out:
        out.write('')
        for digest,size,n,inos in hashes:
            paths=[];cats=collections.Counter();prov=collections.Counter()
            for rid,path,cat,allocated,source in db.execute('SELECT root_id,path,category,allocated,sha_provenance FROM files WHERE sha256=? ORDER BY root_id,path',(digest,)):
                paths.append({'root_id':rid,'path':path,'allocated_bytes_per_path':allocated,'category':cat})
                cats[cat]+=1;prov[source]+=1
            rec={'evidence':'sha256_equal_distinct_inodes','sha256':digest,'size_bytes':size,'path_count':n,'distinct_inode_count':inos,'category_path_counts':dict(cats),'sha_provenance_counts':dict(prov),'paths':paths}
            out.write(json.dumps(rec,ensure_ascii=False,separators=(',',':'))+'\n')
            db.execute('INSERT OR REPLACE INTO groups VALUES (?,?,?,?,?,?,?,?)',('sha256',digest,size,n,inos,json.dumps(dict(cats),sort_keys=True),json.dumps(paths,ensure_ascii=False,separators=(',',':')),json.dumps(dict(prov),sort_keys=True)))
    db.commit()

    totals={}
    for cat,n,logical,allocated in db.execute('SELECT category,COUNT(*),SUM(size),SUM(allocated) FROM files WHERE excluded_reason IS NULL GROUP BY category'):
        totals[cat]={'path_count':n,'logical_bytes':logical or 0,'allocated_bytes_per_path':allocated or 0}
    dup_by_cat=collections.defaultdict(lambda:{'duplicate_path_count':0,'duplicate_logical_bytes':0,'distinct_inode_count':0,'sha_duplicate_groups':0,'hardlink_groups':0})
    group_count=0; dup_paths=set(); exact_savings_logical=0
    # Same-inode alias paths and distinct-inode SHA groups; potential duplicate bytes are path totals beyond one copy/group.
    sha_path_ids=set()
    for typ,key,size,n,inos,cj,pj,pr in db.execute("SELECT * FROM groups WHERE group_kind='sha256'"):
        paths=json.loads(pj); cats=collections.Counter(p['category'] for p in paths)
        exact_savings_logical += size*(n-1); group_count+=1
        sha_path_ids.update((p['root_id'],p['path']) for p in paths)
        keep=1
        for cat,c in cats.items():
            dup=max(0,c-keep);keep=max(0,keep-c)
            d=dup_by_cat[cat];d['duplicate_path_count']+=dup;d['duplicate_logical_bytes']+=size*dup;d['distinct_inode_count']+=inos;d['sha_duplicate_groups']+=1
    for typ,key,size,n,inos,cj,pj,pr in db.execute("SELECT * FROM groups WHERE group_kind='same_inode'"):
        paths=json.loads(pj)
        remaining=[p for p in paths if (p['root_id'],p['path']) not in sha_path_ids]
        if len(remaining)<2: continue
        cats=collections.Counter(p['category'] for p in remaining)
        exact_savings_logical += size*(len(remaining)-1); group_count+=1
        keep=1
        for cat,c in cats.items():
            dup=max(0,c-keep);keep=max(0,keep-c)
            d=dup_by_cat[cat];d['duplicate_path_count']+=dup;d['duplicate_logical_bytes']+=size*dup;d['hardlink_groups']+=1
    total_paths=db.execute('SELECT COUNT(*) FROM files WHERE excluded_reason IS NULL').fetchone()[0]
    total_bytes=db.execute('SELECT SUM(size) FROM files WHERE excluded_reason IS NULL').fetchone()[0] or 0
    candidate_bytes=sum(size*paths for size,paths,inos in candidates)
    singleton_bytes=sum(r[0] for r in db.execute('SELECT SUM(size) FROM files WHERE excluded_reason IS NULL AND size NOT IN (SELECT size FROM candidates)').fetchall() if r[0] is not None)
    prior_sha_paths=db.execute("SELECT COUNT(*) FROM files WHERE sha_provenance='prior_full_manifest_identity_match'").fetchone()[0]
    summary={'schema':'balloonspace-duplicate-census/v1','created_utc':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()),'coverage_source':'report/coverage/entries.jsonl.gz + coverage-summary.json','coverage_complete':cov['complete'],'scope':{'roots':roots,'worktree_only':True,'main_project_root_files_excluded':True,'no_symlink_following':True,'git_ai_subtrees_excluded':True,'secrets_signing_material_excluded_before_content_read':True},'method':{'size_grouping':'candidate if at least two distinct (device,inode) identities share size; all other files remain nonhashed singletons unless same inode aliases are known from metadata','prior_sha_provenance':'git/<mapped-worktree>/files-after.jsonl SHA reused only when current device/inode/size/mtime_ns match','current_hashing':'SHA-256, O_NOFOLLOW, before/opened/during/after identity checks; unstable paths omitted from hash groups','allocated_bytes':'st_blocks*512 summed per pathname; APFS COW/snapshot unique physical allocation is unknown','selected_bytes':'regular-file paths only; logical size sum can count hardlink paths repeatedly'},'worktree_count':len(roots),'regular_file_paths':total_paths,'selected_logical_bytes_per_path':total_bytes,'selected_allocated_bytes_per_path':db.execute('SELECT SUM(allocated) FROM files WHERE excluded_reason IS NULL').fetchone()[0] or 0,'categories':totals,'candidate_same_size_path_count':sum(x[1] for x in candidates),'candidate_same_size_inode_count':sum(x[2] for x in candidates),'candidate_same_size_logical_bytes_per_path':candidate_bytes,'noncandidate_singleton_logical_bytes':singleton_bytes,'nonhashed_candidate_bytes':db.execute('SELECT SUM(size) FROM files WHERE excluded_reason IS NULL AND size IN (SELECT size FROM candidates) AND sha256 IS NULL').fetchone()[0] or 0,'prior_sha_reused_paths':prior_sha_paths,'newly_hashed_file_paths':hashed,'newly_hashed_distinct_inode_count':db.execute("SELECT COUNT(DISTINCT device||':'||inode) FROM files WHERE sha_provenance='current_sha256_stable_identity'").fetchone()[0],'newly_hashed_logical_bytes':db.execute("SELECT SUM(size) FROM files WHERE sha_provenance='current_sha256_stable_identity'").fetchone()[0] or 0,'unstable_hash_candidates':unstable,'exact_duplicate_group_count':group_count,'duplicate_path_excess_logical_bytes':exact_savings_logical,'duplicate_groups_jsonl':str(GROUPS.relative_to(REPO)),'database':str(DB.relative_to(REPO)),'nonhashed_singleton_logical_bytes':singleton_bytes,'candidate_size_group_count':len(candidates),'duplicate_by_category':dict(dup_by_cat),'candidate_size_groups_top':sorted([{'size':s,'path_count':n,'distinct_inode_count':i,'candidate_logical_bytes':s*n} for s,n,i in candidates],key=lambda x:(-x['candidate_logical_bytes'],x['size']))[:100]}
    SUMMARY.write_text(json.dumps(summary,indent=2,ensure_ascii=False)+'\n')
    db.close()
    print(json.dumps({k:summary[k] for k in ['worktree_count','regular_file_paths','selected_logical_bytes_per_path','candidate_same_size_logical_bytes_per_path','prior_sha_reused_paths','newly_hashed_file_paths','newly_hashed_logical_bytes','exact_duplicate_group_count','duplicate_path_excess_logical_bytes','unstable_hash_candidates']},indent=2))

if __name__=='__main__': main()
