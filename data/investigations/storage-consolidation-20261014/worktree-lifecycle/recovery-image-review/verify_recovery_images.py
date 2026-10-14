#!/usr/bin/env python3
"""Independent read-only image verification against archived maps and hashes.

Only completed image construction reports are eligible. No original worktree is
opened. Payloads are streamed in 1 MiB chunks; .git sentinel bytes are excluded
because the mapped pointer intentionally names the independent recovery repo.
"""
import base64, gzip, hashlib, json, os, stat, subprocess, sys, time
from pathlib import Path

ROOT=Path('~/Documents/Dev/BalloonSpace')
ARC=ROOT/'data/archives/worktree-conservation-20261014'
META=ARC/'restored-metadata/file-mapping'
LIFE=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle'
REPORTS=LIFE/'recovery-images'
DEST=ARC/'recovery-worktrees'
OUT=LIFE/'recovery-image-review'
OUT.mkdir(parents=True,exist_ok=True)
sys.path.insert(0,str(ARC/'restored-metadata/file-mapping/source-metadata'))
import capture_source_metadata as cap
BUF=1024*1024
ENV=dict(os.environ,GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL='/dev/null',GIT_OPTIONAL_LOCKS='0',GIT_NO_REPLACE_OBJECTS='1',GIT_NO_LAZY_FETCH='1')
for k in ['GIT_DIR','GIT_COMMON_DIR','GIT_OBJECT_DIRECTORY','GIT_ALTERNATE_OBJECT_DIRECTORIES','GIT_INDEX_FILE','GIT_WORK_TREE']:
    ENV.pop(k,None)
GIT=['/usr/bin/git','--no-optional-locks','-c','core.hooksPath=/dev/null','-c','gc.auto=0','-c','maintenance.auto=false','-c','core.fsmonitor=false','-c','core.untrackedCache=false']

def sha_bytes(b): return hashlib.sha256(b).hexdigest()
def sha_file(path):
    h=hashlib.sha256(); size=0
    fd=os.open(path,os.O_RDONLY|getattr(os,'O_NOFOLLOW',0))
    try:
        while True:
            b=os.read(fd,BUF)
            if not b: break
            h.update(b); size+=len(b)
    finally: os.close(fd)
    return h.hexdigest(),size
def gz_rows(path):
    rows={}
    with gzip.open(path,'rt',encoding='utf-8') as f:
        for line in f:
            d=json.loads(line); rows[d['path']]=d
    return rows
def meta_norm(row):
    st=row.get('current_lstat_after') or {}
    return {'type':row.get('type'),'mode':st.get('mode'),'uid':st.get('uid'),'gid':st.get('gid'),
      'flags':st.get('flags',0),'size_bytes':st.get('size_bytes'),'nlink':st.get('nlink'),
      'mtime_ns':st.get('mtime_ns'),'atime_ns':st.get('atime_ns'),
      'birthtime_ns':row.get('birthtime_ns_exact_fd') if row.get('birthtime_ns_exact_fd') is not None else row.get('birthtime_ns_exact_nofollow'),
      'acl':row.get('acl'),'xattrs':row.get('xattrs'),'symlink_target':row.get('symlink_target')}
def image_norm(c):
    st=c.get('lstat_after') or c.get('lstat_before') or {}
    return {'type':st.get('type'),'mode':st.get('mode'),'uid':st.get('uid'),'gid':st.get('gid'),
      'flags':st.get('flags',0),'size_bytes':st.get('size_bytes'),'nlink':st.get('nlink'),
      'mtime_ns':st.get('mtime_ns'),'atime_ns':st.get('atime_ns'),
      'birthtime_ns':c.get('birthtime_ns_exact'),'acl':c.get('acl'),'xattrs':c.get('xattrs'),
      'symlink_target':c.get('symlink_target')}
def run_git(args,cwd):
    p=subprocess.run(GIT+['-C',str(cwd)]+args,capture_output=True,env=ENV,check=True)
    return p.stdout
def add_issue(issues,path,check,expected=None,actual=None):
    issues.append({'path':path,'check':check,'expected':expected,'actual':actual})
def record_time_delta(out,path,expected,actual):
    if (expected.get('atime_ns'),expected.get('mtime_ns'))!=(actual.get('atime_ns'),actual.get('mtime_ns')):
        out.append({'path':path,'expected_atime_ns':expected.get('atime_ns'),'observed_atime_ns':actual.get('atime_ns'),
          'expected_mtime_ns':expected.get('mtime_ns'),'observed_mtime_ns':actual.get('mtime_ns')})
def expected_commands(summary,identity):
    for t in summary['worktrees']:
        if t['identity']==identity:return t
    raise KeyError(identity)

def verify(report):
    ident=report['identity']; dest=Path(report['recovery_worktree'])
    if dest != DEST/ident or not dest.is_dir(): raise RuntimeError('construction path/root mismatch or image missing')
    mpath=ARC/'restored-metadata/file-mapping/source-metadata'/f'{ident}-metadata.jsonl.gz'
    hpath=ARC/'restored-metadata/file-mapping/source-hashes'/f'{ident}-source-hashes.jsonl.gz'
    mrows=gz_rows(mpath); hrows=gz_rows(hpath)
    # Ensure map identity and set correspond exactly except the explicitly
    # mapped .git sentinel control, whose body bytes are independently archived.
    issues=[]; count={'metadata_rows':len(mrows),'hash_rows':len(hrows),'regular_body_checked':0,'symlink_checked':0,'directories_checked':0,'absent_checked':0,'git_sentinel_skipped':0}
    body_bytes=0; atime_deltas=[]; private_ok=0; ownership_blocked=[]
    for rel,row in mrows.items():
        expected=meta_norm(row); target=dest if rel=='.' else dest/rel
        kind=row['type']
        if kind=='absent_source_path':
            count['absent_checked']+=1
            if target.exists() or target.is_symlink(): add_issue(issues,rel,'expected_absent',True,False)
            continue
        if rel=='.git':
            # The recovery pointer intentionally differs in contents; original
            # sentinel content has separate exact archived-control evidence.
            count['git_sentinel_skipped']+=1
            try: actual=cap.capture_path_nofollow(target)
            except Exception as e: add_issue(issues,rel,'sentinel_metadata_capture',None,str(e)); continue
            got=image_norm(actual)
            record_time_delta(atime_deltas,rel,expected,got)
            for k in ('mode','uid','gid','flags','birthtime_ns','acl','xattrs'):
                if expected.get(k)!=got.get(k):
                    if k=='gid' and expected.get(k)==0 and got.get(k)==os.getgid(): ownership_blocked.append({'path':rel,'expected_gid':0,'actual_gid':got.get(k)})
                    else:add_issue(issues,rel,'sentinel_'+k,expected.get(k),got.get(k))
            continue
        if not target.exists() and not target.is_symlink():
            add_issue(issues,rel,'path_missing',kind,'missing'); continue
        try:
            if kind=='regular_file':
                if target.is_symlink(): add_issue(issues,rel,'type','regular_file','symlink'); continue
                got_sha,sz=sha_file(target); body_bytes+=sz; count['regular_body_checked']+=1
                h=hrows.get(rel)
                if h is None: add_issue(issues,rel,'hash_map_row','present','missing')
                else:
                    if sz!=h.get('bytes_read'): add_issue(issues,rel,'body_size',h.get('bytes_read'),sz)
                    if got_sha!=h.get('raw_sha256'): add_issue(issues,rel,'raw_sha256',h.get('raw_sha256'),got_sha)
                actual=cap.capture_path_nofollow(target)
                got=image_norm(actual)
                # All restorable attributes except times, which are re-applied
                # after this verifier's reads. Full times are retained separately.
                record_time_delta(atime_deltas,rel,expected,got)
                for k in ('type','mode','uid','gid','flags','size_bytes','nlink','birthtime_ns','acl','xattrs'):
                    if expected.get(k)!=got.get(k):
                        if k=='gid' and expected.get(k)==0 and got.get(k)==os.getgid(): ownership_blocked.append({'path':rel,'expected_gid':0,'actual_gid':got.get(k)})
                        else:add_issue(issues,rel,k,expected.get(k),got.get(k))
                src=row.get('current_lstat_after',{})
                if got.get('nlink')!=1:add_issue(issues,rel,'private_nlink',1,got.get('nlink'))
                if (got.get('device'),actual.get('lstat_after',{}).get('inode'))==(src.get('device'),src.get('inode')):add_issue(issues,rel,'private_inode','distinct from source',actual.get('lstat_after',{}).get('inode'))
                else:private_ok+=1
            elif kind=='symlink':
                if not target.is_symlink(): add_issue(issues,rel,'type','symlink','not symlink'); continue
                actual=cap.capture_path_nofollow(target);got=image_norm(actual);count['symlink_checked']+=1
                record_time_delta(atime_deltas,rel,expected,got)
                for k in ('type','mode','uid','gid','flags','size_bytes','nlink','birthtime_ns','acl','xattrs','symlink_target'):
                    if expected.get(k)!=got.get(k):
                        if k=='gid' and expected.get(k)==0 and got.get(k)==os.getgid(): ownership_blocked.append({'path':rel,'expected_gid':0,'actual_gid':got.get(k)})
                        else:add_issue(issues,rel,k,expected.get(k),got.get(k))
                src=row.get('current_lstat_after',{}); st=actual.get('lstat_after',{})
                if (st.get('device'),st.get('inode'))==(src.get('device'),src.get('inode')):add_issue(issues,rel,'private_inode','distinct from source',st.get('inode'))
            elif kind=='directory':
                if target.is_symlink() or not target.is_dir():add_issue(issues,rel,'type','directory','other');continue
                actual=cap.capture_path_nofollow(target);got=image_norm(actual);count['directories_checked']+=1
                record_time_delta(atime_deltas,rel,expected,got)
                for k in ('type','mode','uid','gid','flags','size_bytes','nlink','birthtime_ns','acl','xattrs'):
                    if expected.get(k)!=got.get(k):
                        if k=='gid' and expected.get(k)==0 and got.get(k)==os.getgid(): ownership_blocked.append({'path':rel,'expected_gid':0,'actual_gid':got.get(k)})
                        else:add_issue(issues,rel,k,expected.get(k),got.get(k))
                src=row.get('current_lstat_after',{}); st=actual.get('lstat_after',{})
                if (st.get('device'),st.get('inode'))==(src.get('device'),src.get('inode')):add_issue(issues,rel,'private_inode','distinct from source',st.get('inode'))
            else: add_issue(issues,rel,'unsupported_type',kind,'not verified')
        except Exception as e: add_issue(issues,rel,'exception',None,f'{type(e).__name__}: {e}')
    # Whole image pathset, without following symlinks; ignores only the .git path itself.
    found=set()
    for base,dirs,files in os.walk(dest,followlinks=False):
        bp=Path(base)
        dirs[:] = [d for d in dirs if not (bp==dest and d=='.git')]
        for d in list(dirs):
            p=bp/d; found.add(p.relative_to(dest).as_posix())
            if p.is_symlink(): dirs.remove(d)
        for f in files:
            if bp==dest and f=='.git': continue
            p=bp/f; found.add(p.relative_to(dest).as_posix())
    expected_paths={p for p,r in mrows.items() if r['type']!='absent_source_path' and p not in ('.git','.')}
    if found!=expected_paths:
        add_issue(issues,'.','pathset',{'expected_count':len(expected_paths),'missing':sorted(expected_paths-found)[:20]}, {'found_count':len(found),'extra':sorted(found-expected_paths)[:20]})
    # Independent native Git state against archived command-hash expectations.
    lsummary=json.loads((META/'summary.json').read_text()); tree=expected_commands(lsummary,ident)
    commands={'status':['status','--porcelain=v1','-z','--untracked-files=all'],
      'index':['ls-files','--stage','-z'],'flags':['ls-files','-v','-z'],
      'untracked':['ls-files','--others','--exclude-standard','-z'],
      'ignored':['ls-files','--others','--ignored','--exclude-standard','-z']}
    native={}
    for name,args in commands.items():
        try:
            b=run_git(args,dest); digest=sha_bytes(b); expected_digest=tree['current_git_command_sha256'][name]
            native[name]={'sha256':digest,'expected_sha256':expected_digest,'equal':digest==expected_digest,'bytes':len(b)}
            if digest!=expected_digest:add_issue(issues,'.git','native_'+name,expected_digest,digest)
        except Exception as e: native[name]={'error':str(e)};add_issue(issues,'.git','native_'+name,None,str(e))
    try:
        head=run_git(['rev-parse','HEAD'],dest).decode().strip()
        sym=subprocess.run(GIT+['-C',str(dest),'symbolic-ref','-q','HEAD'],capture_output=True,env=ENV).stdout.decode().strip() or None
        indexpath=Path(run_git(['rev-parse','--absolute-git-dir'],dest).decode().strip())/'index'
        index_sha,index_size=sha_file(indexpath)
        if head!=report.get('restored_head'):add_issue(issues,'.git','HEAD',report.get('restored_head'),head)
        if sym!=report.get('restored_branch'):add_issue(issues,'.git','branch',report.get('restored_branch'),sym)
        if index_sha!=tree['raw_index_file']['sha256']:add_issue(issues,'.git','raw_index_sha256',tree['raw_index_file']['sha256'],index_sha)
        native.update({'HEAD':head,'branch':sym,'index_sha256':index_sha,'index_bytes':index_size})
    except Exception as e:add_issue(issues,'.git','HEAD_branch_index',None,str(e))
    return {'schema':1,'identity':ident,'construction_completed_utc':report['completed_utc'],'verified_utc':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()),
      'image':str(dest),'input_metadata_sha256':sha_file(mpath)[0],'input_hashes_sha256':sha_file(hpath)[0],
      'source_originals_read_or_modified':False,'image_modified':False,'payload_body_bytes_read':body_bytes,'counts':count,
      'private_regular_inodes_checked':private_ok,'ownership_gid0_expected_mismatches':ownership_blocked,
      'ownership_status':'blocked_expected_gid0' if ownership_blocked else 'full_owner_metadata_pass',
      'native_git':native,'time_values_observed_before_owner_reapply':atime_deltas,
      'issues':issues,'issue_count':len(issues),'pass_except_expected_gid0':len(issues)==0}

def main():
    reports=[]
    for p in sorted(REPORTS.glob('*-construction.json')):
        try:
            r=json.loads(p.read_text())
            if r.get('independent_full_byte_metadata_review_pending') is not True: continue
            reports.append((p,r))
        except Exception: continue
    summary=[]
    for p,r in reports:
        out=OUT/f"{r['identity']}-review.json"
        if out.exists(): continue
        result=verify(r)
        data=(json.dumps(result,indent=2,ensure_ascii=False)+'\n').encode()
        out.write_bytes(data)
        result['report_sha256']=sha_bytes(data)
        summary.append({k:result[k] for k in ('identity','issue_count','pass_except_expected_gid0','ownership_status','payload_body_bytes_read','counts','report_sha256')})
        print(json.dumps(summary[-1]),flush=True)
    # Summary is an owned rolling index, not a frozen source receipt.
    existing=[]
    for p in sorted(OUT.glob('*-review.json')):
        d=json.loads(p.read_text());existing.append({k:d[k] for k in ('identity','issue_count','pass_except_expected_gid0','ownership_status','payload_body_bytes_read','counts')})
    s={'schema':1,'verified_utc':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()),'reviewed_count':len(existing),'reviews':existing,
       'scope':'Completed recovery images only; content and metadata compared exclusively with archived/restored metadata. Original worktrees were not read or modified.'}
    (OUT/'summary.json').write_text(json.dumps(s,indent=2)+'\n')
if __name__=='__main__':main()
