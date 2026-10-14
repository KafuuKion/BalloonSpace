#!/usr/bin/env python3
"""Finalize duplicate groups from the completed census SQLite database."""
import collections, json, pathlib, sqlite3, time
from census_duplicates import REPO, TOPIC, OUT, DB, SUMMARY, GROUPS

def main():
    db=sqlite3.connect(DB)
    db.execute('CREATE INDEX IF NOT EXISTS files_sha ON files(sha256)')
    db.execute('DELETE FROM groups'); db.commit()
    inode_rows=list(db.execute('SELECT device,inode,MIN(size),COUNT(*) FROM files WHERE excluded_reason IS NULL GROUP BY device,inode HAVING COUNT(*)>1'))
    with GROUPS.open('w',encoding='utf-8') as out:
        for dev,ino,size,n in inode_rows:
            paths=[]; cats=collections.Counter()
            for rid,path,cat,allocated,mt in db.execute('SELECT root_id,path,category,allocated,mtime_ns FROM files WHERE device=? AND inode=? AND excluded_reason IS NULL ORDER BY root_id,path',(dev,ino)):
                paths.append({'root_id':rid,'path':path,'allocated_bytes_per_path':allocated,'mtime_ns':mt,'category':cat});cats[cat]+=1
            if len(paths)<2: continue
            rec={'evidence':'same_device_inode','size_bytes':size,'path_count':n,'distinct_inode_count':1,'category_path_counts':dict(cats),'paths':paths}
            out.write(json.dumps(rec,ensure_ascii=False,separators=(',',':'))+'\n')
            db.execute('INSERT INTO groups VALUES (?,?,?,?,?,?,?,?)',('same_inode',f'{dev}:{ino}',size,n,1,json.dumps(dict(cats),sort_keys=True),json.dumps(paths,ensure_ascii=False,separators=(',',':')),'filesystem_identity'))
        db.commit()
        sha_groups=list(db.execute('SELECT sha256,MIN(size),COUNT(*),COUNT(DISTINCT device||":"||inode) FROM files WHERE excluded_reason IS NULL AND sha256 IS NOT NULL GROUP BY sha256 HAVING COUNT(*)>1 AND COUNT(DISTINCT device||":"||inode)>1 ORDER BY MIN(size),sha256'))
        for digest,size,n,inos in sha_groups:
            paths=[];cats=collections.Counter();prov=collections.Counter()
            for rid,path,cat,allocated,mt,source in db.execute('SELECT root_id,path,category,allocated,mtime_ns,sha_provenance FROM files WHERE sha256=? AND excluded_reason IS NULL ORDER BY root_id,path',(digest,)):
                paths.append({'root_id':rid,'path':path,'allocated_bytes_per_path':allocated,'mtime_ns':mt,'category':cat});cats[cat]+=1;prov[source]+=1
            rec={'evidence':'sha256_equal_distinct_inodes','sha256':digest,'size_bytes':size,'path_count':n,'distinct_inode_count':inos,'category_path_counts':dict(cats),'sha_provenance_counts':dict(prov),'paths':paths}
            out.write(json.dumps(rec,ensure_ascii=False,separators=(',',':'))+'\n')
            db.execute('INSERT INTO groups VALUES (?,?,?,?,?,?,?,?)',('sha256',digest,size,n,inos,json.dumps(dict(cats),sort_keys=True),json.dumps(paths,ensure_ascii=False,separators=(',',':')),json.dumps(dict(prov),sort_keys=True)))
    db.commit()
    totals={}
    for cat,n,logical,allocated in db.execute('SELECT category,COUNT(*),SUM(size),SUM(allocated) FROM files WHERE excluded_reason IS NULL GROUP BY category'):
        totals[cat]={'path_count':n,'logical_bytes':logical or 0,'allocated_bytes_per_path':allocated or 0}
    dup_by_cat=collections.defaultdict(lambda:{'duplicate_path_count':0,'duplicate_logical_bytes':0,'sha_duplicate_groups':0,'hardlink_groups':0})
    exact_group_count=0;duplicate_excess_bytes=0
    sha_path_ids=set()
    for typ,key,size,n,inos,cj,pj,pr in db.execute("SELECT * FROM groups WHERE group_kind='sha256'"):
        paths=json.loads(pj);cats=collections.Counter(p['category'] for p in paths)
        sha_path_ids.update((p['root_id'],p['path']) for p in paths)
        duplicate_excess_bytes+=size*(n-1);exact_group_count+=1
        keep=1
        for cat,c in cats.items():
            dup=max(0,c-keep);keep=max(0,keep-c)
            d=dup_by_cat[cat];d['duplicate_path_count']+=dup;d['duplicate_logical_bytes']+=size*dup;d['sha_duplicate_groups']+=1
    for typ,key,size,n,inos,cj,pj,pr in db.execute("SELECT * FROM groups WHERE group_kind='same_inode'"):
        paths=json.loads(pj);remaining=[p for p in paths if (p['root_id'],p['path']) not in sha_path_ids]
        if len(remaining)<2:continue
        cats=collections.Counter(p['category'] for p in remaining)
        duplicate_excess_bytes+=size*(len(remaining)-1);exact_group_count+=1
        keep=1
        for cat,c in cats.items():
            dup=max(0,c-keep);keep=max(0,keep-c)
            d=dup_by_cat[cat];d['duplicate_path_count']+=dup;d['duplicate_logical_bytes']+=size*dup;d['hardlink_groups']+=1
    preflight=json.loads((OUT/'preflight.json').read_text())
    coverage=json.loads((TOPIC/'report/coverage/coverage-summary.json').read_text())
    roots={r['root_id']:r['path'] for r in coverage['roots'] if r['root_id']!='main-project'}
    prior=db.execute("SELECT COUNT(*) FROM files WHERE sha_provenance='prior_full_manifest_identity_match'").fetchone()[0]
    hashed=db.execute("SELECT COUNT(*),SUM(size) FROM files WHERE sha_provenance='current_sha256_stable_identity'").fetchone()
    unhash=db.execute('SELECT COUNT(*),SUM(size) FROM files WHERE excluded_reason LIKE "hash_unstable:%"').fetchone()
    singleton=db.execute('SELECT COUNT(*),SUM(size) FROM files WHERE excluded_reason IS NULL AND size NOT IN (SELECT size FROM candidates)').fetchone()
    candidate_total=db.execute('SELECT SUM(size*path_count) FROM candidates').fetchone()[0] or 0
    candidate_unhash=db.execute('SELECT SUM(size) FROM files WHERE excluded_reason IS NULL AND size IN (SELECT size FROM candidates) AND sha256 IS NULL').fetchone()[0] or 0
    groups_top=[{'group_kind':t,'size_bytes':s,'path_count':n,'distinct_inode_count':i,'excess_bytes':s*(n-1),'group_key':k} for t,k,s,n,i in db.execute('SELECT group_kind,group_key,size,path_count,distinct_inode_count FROM groups ORDER BY size*(path_count-1) DESC LIMIT 100')]
    selected_bytes=db.execute('SELECT SUM(size) FROM files WHERE excluded_reason IS NULL').fetchone()[0] or 0
    for values in totals.values(): values['logical_percent_of_selected']=(values['logical_bytes']/selected_bytes*100 if selected_bytes else 0)
    summary={'schema':'balloonspace-duplicate-census/v1','created_utc':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()),'coverage_source':'report/coverage/entries.jsonl.gz + coverage-summary.json','coverage_complete':coverage['complete'],'scope':{'roots':roots,'worktree_only':True,'main_project_root_files_excluded':True,'no_symlink_following':True,'git_ai_subtrees_excluded':True,'secret_and_signing_paths_excluded_before_content_read':True},'method':{'size_grouping':'candidate if at least two distinct (device,inode) identities share size; other files remain nonhashed singletons unless same-inode aliases are proven by metadata','prior_sha':'reused from git/<mapped-worktree>/files-after.jsonl only where current device/inode/size/mtime_ns matched','new_hash':'SHA-256 with O_NOFOLLOW and before/opened/during/after lstat identity checks','allocated_bytes':'st_blocks*512 summed per pathname; APFS COW/snapshot unique physical allocation is unknown','duplicate_bytes':'logical path excess over one path per exact byte group; hardlink and SHA evidence are not double-counted'},'worktree_count':len(roots),'regular_file_paths':db.execute('SELECT COUNT(*) FROM files WHERE excluded_reason IS NULL').fetchone()[0],'selected_logical_bytes_per_path':selected_bytes,'selected_allocated_bytes_per_path':db.execute('SELECT SUM(allocated) FROM files WHERE excluded_reason IS NULL').fetchone()[0] or 0,'categories':totals,'same_size_candidate_paths':preflight['candidate_paths'],'same_size_candidate_distinct_inodes':preflight['candidate_distinct_inodes'],'same_size_candidate_logical_bytes_per_path':candidate_total,'noncandidate_singleton_path_count':singleton[0] or 0,'noncandidate_singleton_logical_bytes':singleton[1] or 0,'prior_sha_reused_paths':prior,'newly_hashed_file_paths':hashed[0] or 0,'newly_hashed_logical_bytes':hashed[1] or 0,'unstable_hash_candidates':{'path_count':unhash[0] or 0,'bytes':unhash[1] or 0},'unresolved_candidate_hashes':{'path_count':db.execute('SELECT COUNT(*) FROM files WHERE excluded_reason IS NULL AND size IN (SELECT size FROM candidates) AND sha256 IS NULL').fetchone()[0],'bytes':candidate_unhash},'exact_duplicate_group_count':exact_group_count,'duplicate_excess_logical_bytes':duplicate_excess_bytes,'duplicate_excess_percent_of_selected':duplicate_excess_bytes/selected_bytes*100 if selected_bytes else 0,'duplicate_by_category':dict(dup_by_cat),'largest_duplicate_groups':groups_top,'duplicate_groups_jsonl':str(GROUPS.relative_to(REPO)),'database':str(DB.relative_to(REPO))}
    SUMMARY.write_text(json.dumps(summary,indent=2,ensure_ascii=False)+'\n')
    db.close();print(json.dumps({k:summary[k] for k in ['worktree_count','regular_file_paths','selected_logical_bytes_per_path','same_size_candidate_logical_bytes_per_path','prior_sha_reused_paths','newly_hashed_file_paths','newly_hashed_logical_bytes','exact_duplicate_group_count','duplicate_excess_logical_bytes','unstable_hash_candidates','unresolved_candidate_hashes']},indent=2))

if __name__=='__main__':main()
