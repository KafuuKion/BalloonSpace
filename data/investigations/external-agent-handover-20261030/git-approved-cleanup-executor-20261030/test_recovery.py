import pathlib,tempfile,subprocess,json,hashlib,sys,os
ROOT=pathlib.Path(__file__).parent
for phase in ['after_original_rename','after_activation','partial_retirement']:
 root=pathlib.Path(tempfile.mkdtemp(prefix='bs-git-crash-'));repo=root/'repo';repo.mkdir()
 def git(*args):return subprocess.check_output(['/usr/bin/git','-C',str(repo),*args],stderr=subprocess.DEVNULL).strip()
 git('init');git('config','user.email','test@example.invalid');git('config','user.name','Test');(repo/'keep').write_text('keep');(repo/'log').write_text('drop');git('add','.');git('commit','-m','one');old=git('rev-parse','HEAD').decode();blob=git('rev-parse','HEAD:log').decode()
 scope=root/'scope.json';scope.write_text(json.dumps({'fixed_blob_oids':[],'fixed_tree_oids':[],'rewrite_blob_oids':[blob]}));h=hashlib.sha256(scope.read_bytes()).hexdigest()
 wrapper=root/'crash.py';wrapper.write_text('import runpy,os,shutil\noriginal=os.rename\ndef rename(a,b):\n original(a,b)\n if '+repr(phase)+"=='after_original_rename' and str(a).endswith('/.git'):os._exit(71)\n if "+repr(phase)+"=='after_activation' and str(b).endswith('/.git'):os._exit(72)\nos.rename=rename\n"+("def stop(p):\n os._exit(73)\nshutil.rmtree=stop\n"if phase=='partial_retirement'else '')+'runpy.run_path('+repr(str(ROOT/'cleanup.py'))+',run_name="__main__")\n')
 cmd=[sys.executable,str(wrapper),'apply','--repo',str(repo),'--scope',str(scope),'--work-dir',str(root/'work'),'--confirm',h,'--exclusive-writers-stopped'];p=subprocess.run(cmd,capture_output=True);assert p.returncode in [71,72,73],p.stderr
 journal=next((repo/'handover').glob('*/TRANSACTION.json'))
 cmd=[sys.executable,str(ROOT/'cleanup.py'),'recover','--journal',str(journal),'--exclusive-writers-stopped']
 if phase=='partial_retirement':cmd+=['--finish-retirement','--confirm',h]
 p=subprocess.run(cmd,capture_output=True,text=True);assert p.returncode==0,p.stderr
 if phase!='partial_retirement':assert git('rev-parse','HEAD').decode()==old
 else:assert git('rev-parse','HEAD').decode()!=old
 assert(repo/'keep').read_text()=='keep';git('fsck','--full');print('PASS',phase,str(root))
