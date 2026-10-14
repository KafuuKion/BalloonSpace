#!/usr/bin/env python3
"""Reconstruct exact present/absent worktree state from recovered archives and bundle pools.
All writes are isolated recovery files; original worktrees and their Git indexes are read-only.
"""
import collections,copy,ctypes,datetime,gzip,hashlib,json,os,stat,subprocess,sys
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle'
ARC=ROOT/'data/archives/worktree-conservation-20261014'
META=ARC/'restored-metadata';BARE=ARC/'recovery-git.git';DEST=ARC/'recovery-worktrees'
sys.path.insert(0,str(META/'file-mapping/source-metadata'))
import capture_source_metadata as cap
import apply_source_metadata as apply
LIB=cap.LIB;LIB.fclonefileat.argtypes=[ctypes.c_int,ctypes.c_int,ctypes.c_char_p,ctypes.c_uint];LIB.fclonefileat.restype=ctypes.c_int
ENV=dict(os.environ,GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL='/dev/null',GIT_OPTIONAL_LOCKS='0',GIT_NO_REPLACE_OBJECTS='1',GIT_NO_LAZY_FETCH='1')
for k in ['GIT_DIR','GIT_COMMON_DIR','GIT_OBJECT_DIRECTORY','GIT_ALTERNATE_OBJECT_DIRECTORIES','GIT_INDEX_FILE','GIT_WORK_TREE']:ENV.pop(k,None)
BASE=['/usr/bin/git','--no-optional-locks','-c','core.hooksPath=/dev/null','-c','gc.auto=0','-c','maintenance.auto=false','-c','core.fsmonitor=false','-c','core.untrackedCache=false']
def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def sha(p):
    h=hashlib.sha256()
    with p.open('rb') as f:
        for b in iter(lambda:f.read(1024*1024),b''):h.update(b)
    return h.hexdigest()
def guard():
    s=os.statvfs(ROOT)
    if s.f_bavail*s.f_frsize<5*1024**3+512*1024**2:raise RuntimeError('Recovery construction stopped at the user-authorized temporary5GiB reserve plus the separate512MiB task reservation; originals retained.')
def cmd(args,cwd=None):return subprocess.run(BASE+(['-C',str(cwd)] if cwd else ['--git-dir='+str(BARE)])+args,capture_output=True,env=ENV,check=True).stdout
def clone(source,target):
    sfd=os.open(source,os.O_RDONLY|os.O_NOFOLLOW);dfd=os.open(target.parent,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW)
    try:
        if LIB.fclonefileat(sfd,dfd,os.fsencode(target.name),0):raise OSError(ctypes.get_errno(),'fclonefileat')
        s=os.fstat(sfd);t=target.lstat()
        if (s.st_dev,s.st_ino)==(t.st_dev,t.st_ino) or t.st_nlink!=1:raise RuntimeError('Private clone inode/link independence failed.')
        return s.st_ino,t.st_ino
    finally:os.close(sfd);os.close(dfd)
def expected_meta(row):return apply._normalize_for_compare(row)
def restore_metadata(path,row,symlink=False):
    if symlink:return apply.apply_symlink_metadata(path,row)
    fd=os.open(path,os.O_RDONLY|os.O_NOFOLLOW|(os.O_DIRECTORY if path.is_dir() else 0))
    try:
        working=copy.deepcopy(row);m,b,a,x=apply._meta(working)
        # Metadata must be applied while the private destination is owner-writable.
        actual_mode=m['mode'];actual_flags=m.get('flags',0);m['mode']=actual_mode|0o200;m['flags']=0
        result=apply.apply_fd_metadata(fd,working)
        if actual_flags and LIB.fchflags(fd,actual_flags):raise OSError(ctypes.get_errno(),'restore flags')
        # BSD hidden flags and FinderInfo's invisible bit need both representations.
        # fchflags updates the flag without restoring the FinderInfo bit cleared by
        # the temporary flag reset, so restore xattrs again after setting flags.
        attr_errors=[];apply._apply_xattrs_fd(fd,apply._meta(row)[3],attr_errors)
        if attr_errors:raise RuntimeError('Final source xattr restoration failed: '+str(attr_errors))
        os.fchmod(fd,actual_mode)
        captured=cap.capture_fd(fd);wanted=expected_meta(row);got=expected_meta(captured)
        mismatch=[{'field':k,'expected':wanted[k],'actual':got[k]} for k in wanted if wanted[k]!=got[k]]
        # Historical GID0 copies remain explicit blocked recoveries; no source normalization.
        known_owner_only=bool(mismatch) and all(d['field']=='gid' and d['expected']==0 and d['actual']==os.getgid() for d in mismatch)
        if mismatch and not known_owner_only:raise RuntimeError('Unexpected recovery metadata mismatch: '+str(mismatch))
        if any(z['field']!='owner' for z in result['blockers']):raise RuntimeError('Unexpected metadata API blocker: '+str(result['blockers']))
        return {'blockers':result['blockers'],'mismatches':mismatch,'known_gid0_blocked':known_owner_only,'full_other_metadata_equal':True,'inode':captured['inode'],'device':captured['device']}
    finally:os.close(fd)
def final_times(path,row):
    m,b,a,x=apply._meta(row);os.utime(path,ns=(m['atime_ns'],m['mtime_ns']),follow_symlinks=False)
def main():
    if not json.loads((OUT/'metadata-archive-restoration-proof.json').read_text())['pass']:raise RuntimeError('Verified restored metadata archive required.')
    if not json.loads((OUT/'value-pool-restoration-proof.json').read_text())['pass']:raise RuntimeError('Verified extracted value pool required.')
    maps=json.loads((META/'file-mapping/summary.json').read_text());meta_summary=json.loads((META/'file-mapping/source-metadata/summary.json').read_text())
    plan=json.loads((META/'lifecycle-plan.json').read_text());identities={x['path']:x for x in plan['worktrees'] if not x.get('main')}
    md={x['identity']:x for x in meta_summary['trees']};poolmap={}
    with gzip.open(META/'recovery-content-plan.jsonl.gz','rt') as f:
        for line in f:
            r=json.loads(line);poolmap[r['sha256']]=ARC/('restored-bundle-blob-pool' if r['source']=='verified-shared-bundle' else 'restored-value-pool')/r['sha256']
    admin={}
    with gzip.open(META/'file-mapping/source-metadata/admin-metadata.jsonl.gz','rt') as f:
        for line in f:
            r=json.loads(line)
            if r['kind']=='admin_control':admin[(r['identity'],r['relative_admin_path'])]=r
    DEST.mkdir(exist_ok=True);results=[];reportdir=OUT/'recovery-images';reportdir.mkdir(exist_ok=True)
    # Ordinary internal trees first; their full proof makes supported cold relocation concrete.
    ordered=sorted(maps['worktrees'],key=lambda t:(not(t['path'].startswith(str(ROOT/'data/worktrees')+'/') and not identities[t['path']].get('codex_managed')),t['identity']))
    for tree in ordered:
        if globals().get('ONLY_IDENTITIES') and tree['identity'] not in ONLY_IDENTITIES:continue
        guard();ident=tree['identity'];original=identities[tree['path']];dest=DEST/ident
        if (reportdir/(ident+'-construction.json')).exists():
            results.append(json.loads((reportdir/(ident+'-construction.json')).read_text()));continue
        branch=original.get('branch');existing=dest.exists()
        if not existing:
            args=['worktree','add','--no-checkout']
            if not branch:args+=['--detach',str(dest),tree['HEAD']]
            else:args +=[str(dest),branch.removeprefix('refs/heads/')]
            cmd(args)
        gitdir=Path(cmd(['rev-parse','--absolute-git-dir'],dest).decode().strip())
        if not gitdir.is_relative_to(BARE):raise RuntimeError('Recovery namespace unexpectedly points outside the isolated repository.')
        if cmd(['rev-parse','HEAD'],dest).decode().strip()!=tree['HEAD']:raise RuntimeError('Recovery HEAD differs during resume.')
        indexsrc=ARC/'restored-controls'/ident/'admin/index'
        # --no-checkout may initialize an index; preserve that disposable generated control before replacement.
        if not existing:
            if (gitdir/'index').exists():os.rename(gitdir/'index',gitdir/'index.before-source-restore')
            clone(indexsrc,gitdir/'index')
        if sha(gitdir/'index')!=tree['raw_index_file']['sha256']:raise RuntimeError('Recovery raw index differs during resume.')
        restore_metadata(gitdir/'index',admin[(ident,'index')])
        hs={}
        with gzip.open(META/'file-mapping/source-hashes'/f'{ident}-source-hashes.jsonl.gz','rt') as f:
            for line in f:r=json.loads(line);hs[r['path']]=r
        metadata_file=META/'file-mapping/source-metadata'/md[ident]['file']
        if sha(metadata_file)!=md[ident]['sha256']:raise RuntimeError('Archived metadata map identity mismatch.')
        dirs=[];count=collections.Counter();gid0=0;entries=0
        journal=reportdir/(ident+'-construction.jsonl.gz')
        if journal.exists():
            historical=journal.with_name(journal.name.replace('-construction.','-attempt01-construction.'))
            if historical.exists():raise RuntimeError('More than one incomplete image attempt; inspect explicitly.')
            os.rename(journal,historical)
        with gzip.open(metadata_file,'rt') as src,gzip.open(journal,'xt',compresslevel=6) as j:
            for line in src:
                row=json.loads(line);rel=row['path'];kind=row['type'];entries+=1
                if rel!='.' and any(x in ('','.','..') for x in rel.split('/')):raise RuntimeError('Unsafe archived path.')
                target=dest if rel=='.' else dest/rel
                if kind=='absent_source_path':
                    if target.exists() or target.is_symlink():raise RuntimeError('Sparse path unexpectedly present.')
                    count['absent']+=1;continue
                if kind=='directory':target.mkdir(parents=True,exist_ok=True);dirs.append(row);count['directories']+=1;continue
                target.parent.mkdir(parents=True,exist_ok=True)
                if rel=='.git':
                    result=restore_metadata(target,row);count['mapped_dot_git_control']+=1
                elif kind=='symlink':
                    if not target.is_symlink():os.symlink(row['symlink_target'],target)
                    elif os.readlink(target)!=row['symlink_target']:raise RuntimeError('Existing recovery symlink differs.')
                    result=restore_metadata(target,row,True);count['symlinks']+=1
                    if result['blockers'] and not all(x.get('field')=='owner' for x in result['blockers']):raise RuntimeError('Symlink metadata restoration failed: '+str(result))
                    if result['mismatches'] and not all(x['field']=='gid' and x['expected']==0 and x['actual']==os.getgid() for x in result['mismatches']):raise RuntimeError('Unexpected symlink metadata mismatch.')
                elif kind=='regular_file':
                    h=hs[rel];body=poolmap[h['raw_sha256']]
                    if target.exists():
                        if target.is_symlink() or sha(target)!=h['raw_sha256']:raise RuntimeError('Existing recovery body differs; do not overwrite.')
                        new_inode=target.stat().st_ino
                    else:source_inode,new_inode=clone(body,target)
                    result=restore_metadata(target,row);count['regular_files']+=1
                    if new_inode==h['source_after_lstat']['inode']:raise RuntimeError('Recovered inode aliases original.')
                else:raise RuntimeError('Unrestorable archived filesystem object type.')
                if any(d.get('field')=='gid' for d in result.get('mismatches',[])) or any(b.get('field')=='owner' for b in result.get('blockers',[])):gid0+=1
                j.write(json.dumps({'path':rel,'type':kind,'pool_sha256':hs.get(rel,{}).get('raw_sha256'),'metadata':result,'source_original_used_as_recovery_copy':False},separators=(',',':'))+'\n')
                if entries%1000==0:guard()
            for row in sorted(dirs,key=lambda d:d['path'].count('/'),reverse=True):
                result=restore_metadata(dest if row['path']=='.' else dest/row['path'],row)
                if any(d.get('field')=='gid' for d in result.get('mismatches',[])) or any(b.get('field')=='owner' for b in result.get('blockers',[])):gid0+=1
                j.write(json.dumps({'path':row['path'],'type':'directory','metadata':result},separators=(',',':'))+'\n')
        commands={'status':['status','--porcelain=v1','-z','--untracked-files=all'],
                  'index':['ls-files','--stage','-z'],'flags':['ls-files','-v','-z'],
                  'untracked':['ls-files','--others','--exclude-standard','-z'],
                  'ignored':['ls-files','--others','--ignored','--exclude-standard','-z']}
        checks={}
        for name,args in commands.items():
            value=cmd(args,dest);digest=hashlib.sha256(value).hexdigest();expected=tree['current_git_command_sha256'][name]
            (reportdir/(ident+'-'+name+'.bin')).write_bytes(value);checks[name]={'sha256':digest,'source_sha256':expected,'equal':digest==expected,'bytes':len(value)}
        head=cmd(['rev-parse','HEAD'],dest).decode().strip()
        symbolic=subprocess.run(BASE+['-C',str(dest),'symbolic-ref','-q','HEAD'],capture_output=True,env=ENV).stdout.decode().strip() or None
        index_equal=sha(gitdir/'index')==tree['raw_index_file']['sha256']
        if head!=tree['HEAD'] or symbolic!=(branch or None) or not index_equal or not all(x['equal'] for x in checks.values()):
            receipt={'identity':ident,'status':'native-state-verification-failed','head':head,'branch':symbolic,'index_equal':index_equal,'checks':checks,'original_worktrees_unmodified':True}
            (reportdir/(ident+'-failed.json')).write_text(json.dumps(receipt,indent=2)+'\n');raise RuntimeError('Restored native Git state differs: '+ident)
        # Native status reads bodies. Restore archived access times AFTER those verification reads.
        with gzip.open(metadata_file,'rt') as f:
            for line in f:
                row=json.loads(line)
                if row['type']!='absent_source_path':final_times(dest if row['path']=='.' else dest/row['path'],row)
        result={'schema':1,'completed_utc':utc(),'identity':ident,'source_worktree':tree['path'],'recovery_worktree':str(dest),
            'source_head':tree['HEAD'],'restored_head':head,'source_branch':branch,'restored_branch':symbolic,
            'source_admin_id':original['admin_id'],'mapped_recovery_admin':str(gitdir),'native_state_checks':checks,'raw_index_equal':index_equal,
            'filesystem_counts':dict(count),'source_metadata_rows':entries,'gid0_blocked_entries':gid0,'full_owner_metadata_eligible':gid0==0,
            'body_source':'Verified archive-extracted value pool or actual bundle-restored Git pool, after separately proved COW representation optimization.',
            'original_worktree_body_clones_used_as_recovery_proof':False,'independent_full_byte_metadata_review_pending':True,
            'original_dot_git_control_conserved_exactly_in_controls_archive':True,'actual_dot_git_pointer_intentionally_mapped_to_independent_recovery_repo':True,
            'private_clone_inodes':True,'journal_sha256':sha(journal)}
        (reportdir/(ident+'-construction.json')).write_text(json.dumps(result,indent=2)+'\n');results.append(result)
        print(json.dumps({'stage':'recovery-image','identity':ident,'counts':dict(count),'native_state_pass':True,'gid0_blocked':gid0,'free_bytes':os.statvfs(ROOT).f_bavail*os.statvfs(ROOT).f_frsize}),flush=True)
    (OUT/'recovery-image-construction-summary.json').write_text(json.dumps({'schema':1,'completed_utc':utc(),'worktrees':results,'count':len(results),'source_originals_unmodified':True,'independent_review_pending':True},indent=2)+'\n')
if __name__=='__main__':main()
