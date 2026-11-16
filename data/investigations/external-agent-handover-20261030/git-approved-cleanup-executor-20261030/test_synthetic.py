import tempfile,pathlib,subprocess,json,hashlib,sys
ROOT=pathlib.Path(__file__).parent
r=pathlib.Path(tempfile.mkdtemp(prefix='bs-approved-git-test-')); repo=r/'repo';repo.mkdir()
def git(*args,data=None,cwd=repo):return subprocess.run(['/usr/bin/git','-C',str(cwd),*args],input=data,capture_output=True,check=True).stdout.strip()
git('init');git('config','user.email','test@example.invalid');git('config','user.name','Synthetic')
(repo/'source.swift').write_text('ordinary source\n');(repo/'old.log').write_text('approved obsolete data\n');git('add','.');git('commit','-m','old');old=git('rev-parse','HEAD').decode();blob=git('rev-parse','HEAD:old.log').decode();keep=git('rev-parse','HEAD:source.swift').decode();git('rm','old.log');git('commit','-m','new current');head=git('rev-parse','HEAD').decode();git('update-ref','refs/remotes/example/main',head);git('symbolic-ref','refs/remotes/example/HEAD','refs/remotes/example/main')
loose=git('hash-object','-w','--stdin',data=b'ordinary unreachable code').decode();carrier=git('hash-object','-w','--stdin',data=b'approved obsolete archive').decode();tree=git('mktree',data=('100644 blob '+carrier+'\told.archive\n100644 blob '+keep+'\tsource.swift\n').encode()).decode()
(repo/'source.swift').write_text('USER DIRTY SOURCE\n');(repo/'untracked').write_text('user untracked');wt=r/'linked';git('worktree','add','--detach',str(wt),old);git('update-ref','refs/worktree/private',old,cwd=wt)
scope=r/'scope.json';scope.write_text(json.dumps({'fixed_blob_oids':[carrier],'fixed_tree_oids':[tree],'rewrite_blob_oids':[blob]}));h=hashlib.sha256(scope.read_bytes()).hexdigest()
a=[sys.executable,str(ROOT/'cleanup.py'),'apply','--repo',str(repo),'--scope',str(scope),'--work-dir',str(r/'work'),'--confirm',h,'--exclusive-writers-stopped'];p=subprocess.run(a,capture_output=True,text=True);print(p.stdout,p.stderr);assert p.returncode==0,(r,p.stderr)
assert (repo/'source.swift').read_text()=='USER DIRTY SOURCE\n';assert (repo/'untracked').read_text()=='user untracked';assert git('cat-file','blob',loose)==b'ordinary unreachable code';assert git('rev-parse','HEAD:source.swift').decode()==keep
assert git('show',old+':source.swift')==b'ordinary source';assert git('rev-parse','HEAD').decode()!=head;assert git('symbolic-ref','refs/remotes/example/HEAD')==b'refs/remotes/example/main'
for d in [repo,wt]:
 q=subprocess.run(['/usr/bin/git','-C',str(d),'fsck','--full'],env={**__import__('os').environ,'GIT_NO_REPLACE_OBJECTS':'1'},capture_output=True);assert q.returncode==0,q.stderr
print('PASS',r)
