#!/usr/bin/env python3
"""BalloonSpace exact approved Git data cleanup. No reset/checkout/clean/GC/prune.
Build and verify a self-contained replacement Git directory, then activate it
only after an exclusive-window content CAS. Working-tree files are untouched.
"""
import argparse,base64,collections,hashlib,json,os,pathlib,shutil,subprocess,sys,tempfile,time
sys.setrecursionlimit(100000)
ZERO='0'*40
GIT='/usr/bin/git'

def dump(p,x):
 p=pathlib.Path(p);p.parent.mkdir(parents=True,exist_ok=True)
 fd,name=tempfile.mkstemp(prefix='.'+p.name+'.',dir=p.parent)
 try:
  with os.fdopen(fd,'w') as f:json.dump(x,f,indent=2,ensure_ascii=True);f.write('\n');f.flush();os.fsync(f.fileno())
  os.replace(name,p);syncdir(p.parent)
 finally:
  if os.path.exists(name):os.unlink(name)
def sha(p):
 h=hashlib.sha256()
 with pathlib.Path(p).open('rb') as f:
  for b in iter(lambda:f.read(1024*1024),b''):h.update(b)
 return h.hexdigest()
def syncdir(p):
 fd=os.open(str(p),os.O_RDONLY)
 try:os.fsync(fd)
 finally:os.close(fd)
def durable_tree(root):
 for dp,ds,fs in os.walk(root,topdown=False):
  for name in fs:
   p=pathlib.Path(dp)/name
   if p.is_symlink():raise RuntimeError('Unexpected symlink during durable checkpoint '+str(p))
   fd=os.open(str(p),os.O_RDONLY)
   try:os.fsync(fd)
   finally:os.close(fd)
  syncdir(dp)

def allocated_bytes(root):
 seen=set();total=0
 for p in root.rglob('*'):
  st=p.lstat();key=(st.st_dev,st.st_ino)
  if key not in seen:total+=getattr(st,'st_blocks',0)*512;seen.add(key)
 return total

def file_manifest(root):
 return {str(p.relative_to(root)):{'sha256':sha(p),'mode':p.stat().st_mode & 0o7777} for p in root.rglob('*') if p.is_file() and not p.is_symlink()}

def verify_old_remaining(root,manifest):
 for p in root.rglob('*'):
  if p.is_symlink():raise RuntimeError('Old store acquired a symlink; no retirement')
  if p.is_file():
   r=str(p.relative_to(root))
   if r not in manifest or sha(p)!=manifest[r]['sha256'] or (p.stat().st_mode & 0o7777)!=manifest[r]['mode']:raise RuntimeError('Old store has new/changed data; no retirement: '+r)

def fingerprint(root):
 rows=[]
 for dp,ds,fs in os.walk(root,followlinks=False):
  rel=pathlib.Path(dp).relative_to(root)
  if rel==pathlib.Path('.'):ds[:]=[d for d in ds if d!='objects']
  for n in sorted(ds+fs):
   p=pathlib.Path(dp)/n;r=str(p.relative_to(root));s=p.lstat()
   if p.is_symlink():rows.append((r,'symlink',os.readlink(p)))
   elif p.is_file():rows.append((r,'file',s.st_mode&0o7777,sha(p)))
   else:rows.append((r,'dir',s.st_mode&0o7777))
 return hashlib.sha256(json.dumps(sorted(rows),separators=(',',':')).encode()).hexdigest()
class Git:
 def __init__(self,repo,gd,alternate=None,isolate=False):
  self.repo=pathlib.Path(repo);self.gd=pathlib.Path(gd);self.isolate=isolate;self.env=os.environ.copy()
  for k in ('GIT_DIR','GIT_COMMON_DIR','GIT_WORK_TREE','GIT_INDEX_FILE','GIT_OBJECT_DIRECTORY','GIT_ALTERNATE_OBJECT_DIRECTORIES','GIT_NAMESPACE'):
   self.env.pop(k,None)
  self.env.update(GIT_OPTIONAL_LOCKS='0',GIT_NO_REPLACE_OBJECTS='1')
  if alternate:self.env['GIT_ALTERNATE_OBJECT_DIRECTORIES']=str(alternate)
 def cmd(self,*args):return [GIT,*(['-c','core.hooksPath=/dev/null','-c','core.fsmonitor=false','-c','gc.auto=0','-c','maintenance.auto=false'] if self.isolate else []),'--git-dir='+str(self.gd),'--work-tree='+str(self.repo),*args]
 def run(self,*args,data=None,extra=None,check=True):
  env=self.env.copy();env.update(extra or {})
  r=subprocess.run(self.cmd(*args),input=data,capture_output=True,env=env)
  if check and r.returncode:raise RuntimeError('git '+str(args)+' failed: '+r.stderr.decode(errors='replace')[-4000:])
  return r
 def inventory(self):
  raw=self.run('cat-file','--batch-all-objects','--batch-check=%(objectname) %(objecttype)').stdout
  return dict(line.decode().split() for line in raw.splitlines())
 def refs(self):
  raw=self.run('for-each-ref','--format=%(refname) %(objectname)').stdout
  return dict(line.decode().split(' ',1) for line in raw.splitlines())
 def symbolic_refs(self):
  raw=self.run('for-each-ref','--format=%(refname) %(symref)').stdout
  return {line.decode().split(' ',1)[0] for line in raw.splitlines() if line.decode().split(' ',1)[-1]}
 def indexes(self,gd=None):
  gd=pathlib.Path(gd or self.gd);admins=[gd]+sorted((gd/'worktrees').glob('*')) if (gd/'worktrees').exists() else [gd]
  result={}
  for ad in admins:
   if not ad.is_dir():continue
   p=ad/'index'
   if not p.is_file():continue
   raw=self.run('ls-files','--stage','-z',extra={'GIT_INDEX_FILE':str(p)}).stdout
   rows=[]
   for row in raw.split(b'\0'):
    if not row:continue
    meta,name=row.split(b'\t',1);mode,oid,stage=meta.split()
    rows.append((mode.decode(),oid.decode(),int(stage),base64.b64encode(name).decode()))
   result[str(p.relative_to(gd))]=rows
  return result

def metadata(g,inv):
 p=subprocess.Popen(g.cmd('cat-file','--batch'),stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,env=g.env);data={}
 for oid,kind in inv.items():
  if kind=='blob':continue
  p.stdin.write((oid+'\n').encode());p.stdin.flush();head=p.stdout.readline().decode().split()
  if len(head)!=3 or head[0]!=oid or head[1]!=kind:raise RuntimeError('Unexpected object header '+repr(head))
  n=int(head[2]);v=p.stdout.read(n)
  if len(v)!=n or p.stdout.read(1)!=b'\n':raise RuntimeError('Incomplete metadata '+oid)
  data[oid]=v
 p.stdin.close();err=p.stderr.read();code=p.wait()
 if code:raise RuntimeError(err.decode(errors='replace'))
 return data

def tree_entries(data):
 i=0;out=[]
 while i<len(data):
  e=data.index(b'\0',i);mode,name=data[i:e].split(b' ',1);oid=data[e+1:e+21].hex();i=e+21
  out.append((mode,name,oid))
 return out

def validate_environment(g):
 for dp,ds,fs in os.walk(g.gd,followlinks=False):
  for n in ds+fs:
   p=pathlib.Path(dp)/n
   if p.is_symlink():raise RuntimeError('Git metadata/object symlink requires explicit safe handling: '+str(p))
 if g.run('rev-parse','--show-object-format').stdout.strip()!=b'sha1':raise RuntimeError('Approved OIDs use SHA1; repository object format differs.')
 alt=g.gd/'objects/info/alternates'
 if alt.exists() and alt.read_text().strip():raise RuntimeError('Actual alternates present: independent object-store activation needs explicit alternate handling; no change made.')
 if list((g.gd/'objects/pack').glob('*.promisor')):raise RuntimeError('Actual promisor pack present; this executor does not replace a partial-clone store.')
 # Do not erase or guess ownership of lock/rebase files.
 admins=[g.gd]+list((g.gd/'worktrees').glob('*')) if (g.gd/'worktrees').exists() else [g.gd]
 for ad in admins:
  if not ad.is_dir():continue
  for n in ('index.lock','HEAD.lock','MERGE_HEAD','rebase-merge','rebase-apply','sequencer'):
   if (ad/n).exists():raise RuntimeError('Active/uncertain Git operation '+str(ad/n)+'; leave it untouched, finish that operation first.')
 for p in [g.gd/'packed-refs.lock']+list((g.gd/'refs').rglob('*.lock')):
  if p.exists():raise RuntimeError('Git ref lock exists: '+str(p))
 if hasattr(os,'geteuid') and g.gd.stat().st_uid!=os.geteuid():raise RuntimeError('Run as the Git-directory owner, not sudo/another UID.')

def admin_refs(repo,gd,isolate=False):
 result={'main':Git(repo,gd,isolate=isolate).refs()}
 for ad in sorted((gd/'worktrees').glob('*')):
  if ad.is_dir():result[str(ad.relative_to(gd))]=Git(repo,ad,isolate=isolate).refs()
 return result

def resolve_fixed_scope(inv,data,refs,indexes,fixed_blobs,fixed_trees):
 parents=collections.defaultdict(set);direct=set()
 for o,k in inv.items():
  if k!='tree':continue
  for mode,name,c in tree_entries(data[o]):
   if c in fixed_blobs:direct.add(o)
   if mode in (b'40000',b'040000'):parents[c].add(o)
 closure=set(direct);q=list(direct)
 for c in q:
  for par in parents[c]:
   if par not in closure:closure.add(par);q.append(par)
 issues=[]
 if closure-fixed_trees:issues.append({'new_unlisted_parent_trees':sorted(closure-fixed_trees)})
 for o,k in inv.items():
  if k=='commit':
   t=data[o].split(b'\n',1)[0]
   if t.startswith(b'tree ')and t[5:].decode()in closure:issues.append({'commit_now_uses_fixed_scope':o})
  if k=='tag':
   t=data[o].split(b'\n',1)[0]
   if t.startswith(b'object ')and t[7:].decode()in fixed_blobs|closure:issues.append({'tag_now_uses_fixed_scope':o})
 for name,o in refs.items():
  if o in fixed_blobs|closure:issues.append({'ref_now_uses_fixed_scope':name,'oid':o})
 for name,rows in indexes.items():
  for row in rows:
   if row[1]in fixed_blobs:issues.append({'index_now_uses_fixed_scope':name,'oid':row[1]})
 return issues

def transform(g,inv,data,drop,sg):
 mapped={};newtypes={};signatures=[];visiting=set()
 def save(kind,v):
  o=sg.run('hash-object','-w','-t',kind,'--stdin',data=v).stdout.decode().strip();newtypes[o]=kind;return o
 def conv(o):
  if o in mapped:return mapped[o]
  if o in drop:mapped[o]=None;return None
  if o not in inv:return o # Shallow-parent/submodule identities stay unchanged.
  k=inv[o]
  if k=='blob':mapped[o]=o;return o
  if o in visiting:raise RuntimeError('Metadata cycle '+o)
  visiting.add(o);raw=data[o]
  if k=='tree':
   parts=[]
   for mode,name,c in tree_entries(raw):
    v=c if mode==b'160000'else conv(c)
    if v is not None:parts.append(mode+b' '+name+b'\0'+bytes.fromhex(v))
   v=b''.join(parts)
  elif k in ('commit','tag'):
   head,sep,body=raw.partition(b'\n\n');lines=head.split(b'\n');new=[];changed=False
   for line in lines:
    prefixes=(b'tree ',b'parent ')if k=='commit'else(b'object ',)
    pref=next((p for p in prefixes if line.startswith(p)),None)
    if pref:
     old=line[len(pref):].decode();n=conv(old)
     if n is None:
      if k=='tag':mapped[o]=None;visiting.remove(o);return None
      raise RuntimeError('Commit metadata target unexpectedly removed '+o)
     changed|=n!=old;line=pref+n.encode()
    new.append(line)
   if changed:
    # Do not carry an invalid old cryptographic signature onto a new identity.
    clean=[];skip=False
    for line in new:
     if line.startswith((b'gpgsig ',b'gpgsig-sha256 ',b'mergetag ')):
      skip=True;signatures.append({'object':o,'kind':k,'header':line.split(b' ',1)[0].decode()});continue
     if skip and line.startswith(b' '):continue
     skip=False;clean.append(line)
    new=clean
    if k=='tag':
     for marker in (b'-----BEGIN PGP SIGNATURE-----',b'-----BEGIN SSH SIGNATURE-----'):
      pos=body.find(marker)
      if pos>=0:body=body[:pos];signatures.append({'object':o,'kind':k,'header':'tag_signature'});break
   v=b'\n'.join(new)+sep+body
  else:raise RuntimeError('Unsupported Git object '+k)
  n=o if v==raw else save(k,v);mapped[o]=n;visiting.remove(o);return n
 for o in inv:conv(o)
 return mapped,newtypes,signatures

def rewrite_metadata_files(stage,mapping,sg,indexes,drop):
 changes=[]
 admins=[stage]+list((stage/'worktrees').glob('*')) if(stage/'worktrees').exists()else[stage]
 # Symbolic HEAD names remain; detached HEAD and pseudo-ref OIDs are remapped.
 for ad in admins:
  if not ad.is_dir():continue
  for name in ('HEAD','ORIG_HEAD','FETCH_HEAD','REBASE_HEAD','CHERRY_PICK_HEAD','REVERT_HEAD','BISECT_HEAD','AUTO_MERGE'):
   p=ad/name
   if not p.is_file():continue
   raw=p.read_bytes();out=[]
   for line in raw.splitlines(keepends=True):
    token=line[:40].decode(errors='ignore')
    if len(token)==40 and token in mapping:
     value=mapping[token]
     if value is None:changes.append({'metadata':str(p.relative_to(stage)),'removed_target_oid':token});continue
     line=value.encode()+line[40:]
    out.append(line)
   new=b''.join(out)
   if new!=raw:p.write_bytes(new)
  logroot=ad/'logs'
  if logroot.exists():
   for p in logroot.rglob('*'):
    if not p.is_file():continue
    raw=p.read_bytes();out=[]
    for line in raw.splitlines(keepends=True):
     parts=line.split(b' ',2)
     if len(parts)<3:out.append(line);continue
     for i in (0,1):
      o=parts[i].decode(errors='ignore')
      if o in mapping:parts[i]=(mapping[o]or ZERO).encode()
     if parts[0]==parts[1]==ZERO.encode():continue
     out.append(b' '.join(parts))
    if b''.join(out)!=raw:p.write_bytes(b''.join(out))
 for name,rows in indexes.items():
  victims={r[3]for r in rows if r[1]in drop}
  if not victims:continue
  # Only approved obsolete data entries; all non-target modes/OIDs/stages survive.
  records=b''
  for enc in sorted(victims):
   path=base64.b64decode(enc);records+=b'0 '+ZERO.encode()+b'\t'+path+b'\0'
   for mode,oid,stage_no,e in rows:
    if e==enc and oid not in drop:records+=(mode+' '+oid+' '+str(stage_no)).encode()+b'\t'+path+b'\0'
  sg.run('update-index','-z','--index-info',data=records,extra={'GIT_INDEX_FILE':str(stage/name)})
  changes.append({'index':name,'removed_approved_data_paths_base64':sorted(victims)})
 after=sg.indexes(stage)
 for name,rows in indexes.items():
  expected=sorted(r for r in rows if r[1]not in drop)
  if sorted(after.get(name,[]))!=expected:raise RuntimeError('Non-target index entry changed '+name)
 return changes

def check_graph(inv,data):
 missing=[]
 for o,k in inv.items():
  if k=='blob':continue
  raw=data[o]
  if k=='tree':refs=[(c,False)for mode,name,c in tree_entries(raw)if mode!=b'160000']
  elif k=='commit':refs=[(v[5:].decode(),False)for v in raw.split(b'\n\n',1)[0].splitlines()if v.startswith(b'tree ')]+[(v[7:].decode(),True)for v in raw.split(b'\n\n',1)[0].splitlines()if v.startswith(b'parent ')]
  elif k=='tag':refs=[(v[7:].decode(),False)for v in raw.split(b'\n\n',1)[0].splitlines()if v.startswith(b'object ')]
  else:refs=[]
  for c,parent in refs:
   if c not in inv:missing.append((o,c,parent))
 return missing

def execute(args):
 repo=pathlib.Path(args.repo).resolve();scopepath=pathlib.Path(args.scope).resolve();scope=json.loads(scopepath.read_text());scopehash=sha(scopepath)
 actual=subprocess.run([GIT,'-C',str(repo),'rev-parse','--absolute-git-dir'],capture_output=True,text=True,check=True).stdout.strip();common=pathlib.Path(actual).resolve()
 if (repo/'.git').is_symlink() or common!=repo/'.git' or not(repo/'.git').is_dir():raise RuntimeError('Run this executor against the main project root with its real .git directory.')
 g=Git(repo,common);validate_environment(g)
 if args.mode=='apply'and(not args.exclusive_writers_stopped or args.confirm!=scopehash):raise RuntimeError('Apply requires the exact scope SHA and an exclusive Git-writer maintenance window.')
 out=pathlib.Path(args.work_dir).resolve()if args.work_dir else pathlib.Path(tempfile.mkdtemp(prefix='balloon-git-cleanup-'))
 if out==common or common in out.parents:raise RuntimeError('Work directory must be outside .git including equality.')
 if out.exists() and any(out.iterdir()):raise RuntimeError('Work directory must be fresh/empty; existing files are never overwritten.')
 out.mkdir(parents=True,exist_ok=True)
 if str(out).startswith(str(common)+os.sep):raise RuntimeError('Work directory must be outside original .git.')
 if out.stat().st_dev!=common.stat().st_dev:raise RuntimeError('Use a work directory on the same filesystem as .git for recoverable activation.')
 before_allocated=allocated_bytes(common);before=fingerprint(common);inv=g.inventory();refs=g.refs();allrefs=admin_refs(repo,common);indexes=g.indexes();data=metadata(g,inv)
 fixed_blobs=set(scope['fixed_blob_oids']);fixed_trees=set(scope['fixed_tree_oids']);rewrite=set(scope['rewrite_blob_oids'])
 if fixed_blobs&rewrite:raise RuntimeError('Overlapping fixed/rewrite data scope')
 for o in fixed_blobs|rewrite:
  if o in inv and inv[o]!='blob':raise RuntimeError('Approved blob type mismatch '+o)
 for o in fixed_trees:
  if o in inv and inv[o]!='tree':raise RuntimeError('Approved tree type mismatch '+o)
 issues=[];active_fixed=set()
 for target in fixed_blobs:
  target_issues=resolve_fixed_scope(inv,data,{a+':'+n:o for a,rr in allrefs.items() for n,o in rr.items()},indexes,{target},fixed_trees)
  for item in scope.get('required_preserved_files',[]):
   if target not in item.get('protects_carrier_oids',fixed_blobs):continue
   p=repo/item['path']
   if not p.is_file() or sha(p)!=item['sha256']:target_issues.append({'preservation_file_missing_or_changed':item['path']})
  if target_issues:issues.append({'isolated_carrier_oid':target,'issues':target_issues})
  else:active_fixed.add(target)
 protected=set(scope.get('protected_blob_oids',[]))
 if protected & (fixed_blobs|rewrite):raise RuntimeError('Protected application/source blob intersects deletion scope')
 # A live conflict record is user state, not silently discarded as an old test.
 conflict={r[1]for rows in indexes.values()for r in rows if r[2]!=0 and r[1]in rewrite}
 drop=active_fixed|(rewrite-conflict)
 preserved_index_conflicts=sorted(conflict)
 baseline_missing=check_graph(inv,data)
 plan={'status':'read_only_preflight','repo':str(repo),'common':str(common),'scope_sha256':scopehash,'physical_objects':len(inv),'non_target_blobs':sum(k=='blob'and o not in drop for o,k in inv.items()),'approved_data_present':sorted(drop&set(inv)),'already_absent_approved_data':sorted((fixed_blobs|rewrite)-set(inv)),'fixed_scope_isolated_issues':issues,'rewrite_data_isolated_conflict_oids':preserved_index_conflicts,'refs':refs,'metadata_fingerprint':before,'baseline_missing_links':baseline_missing,'working_tree_files':'never changed by executor','native_application':'not launched','signature_policy':'Changed signed objects cannot retain a valid old signature; signature metadata is stripped and recorded, unchanged signed objects remain byte-identical.','offline_stage_policy':'Only offline replacement Git commands disable hooks/fsmonitor to avoid external side effects; real original config/hooks are unchanged.','original_git_allocated_bytes':before_allocated}
 dump(out/'preflight.json',plan)
 print(json.dumps({'preflight':str(out/'preflight.json'),'scope_sha256':scopehash,'objects':len(inv),'data_to_remove':len(drop&set(inv)),'fixed_scope_isolated':bool(issues),'conflict_data_isolated':len(conflict)},ensure_ascii=False),flush=True)
 if args.mode=='preflight':return
 stage=out/'replacement.git'
 if stage.exists():raise RuntimeError('Use a fresh work directory; replacement.git already exists.')
 shutil.copytree(common,stage,symlinks=True,ignore=lambda d,n:['objects']if pathlib.Path(d)==common else [])
 (stage/'objects/pack').mkdir(parents=True);(stage/'objects/info').mkdir()
 sg=Git(repo,stage,common/'objects',isolate=True)
 mapped,newtypes,sig=transform(g,inv,data,drop,sg)
 desired={v for v in mapped.values()if v is not None}
 if not issues and desired&fixed_trees:raise RuntimeError('Fixed tree closure not fully removed by exact data transform; original repo untouched.')
 changed={o:n for o,n in mapped.items()if n!=o}
 newrefs={name:mapped.get(o,o)for name,o in refs.items()}
 commands=['start'];symbolic=g.symbolic_refs()
 for name,old in refs.items():
  if name in symbolic:continue
  new=newrefs[name]
  if new is None:commands.append('delete '+name+' '+old)
  elif new!=old:commands.append('update '+name+' '+new+' '+old)
 replacements={}
 for old,new in changed.items():
  if new and inv[old]=='commit':
   name='refs/replace/'+old
   if name not in newrefs:newrefs[name]=new;replacements[name]=new;commands.append('create '+name+' '+new)
 # Existing replacement semantics must also follow a rewritten original key.
 for name,old_target in refs.items():
  if not name.startswith('refs/replace/'):continue
  old_key=name[len('refs/replace/'):];new_key=mapped.get(old_key,old_key);new_target=mapped.get(old_target,old_target)
  if new_key and new_target and new_key!=old_key and new_key!=new_target:
   n='refs/replace/'+new_key
   if n in newrefs and newrefs[n]!=new_target:raise RuntimeError('Existing replace-ref migration conflict '+n)
   if n not in newrefs:newrefs[n]=new_target;replacements[n]=new_target;commands.append('create '+n+' '+new_target)
 replace_edges={n[len('refs/replace/'):]:o for n,o in newrefs.items() if n.startswith('refs/replace/') and o}
 for o in replace_edges:
  seen=set();c=o
  while c in replace_edges:
   if c in seen:raise RuntimeError('Replacement cycle would result; original untouched.')
   seen.add(c);c=replace_edges[c]
 commands+=['prepare','commit'];sg.run('update-ref','--stdin',data=('\n'.join(commands)+'\n').encode())
 all_expected_refs={'main':{n:o for n,o in newrefs.items() if o is not None}}
 for admin,rr in allrefs.items():
  if admin=='main':continue
  ag=Git(repo,stage/admin,common/'objects',isolate=True);current=ag.refs();expected={n:mapped.get(o,o) for n,o in rr.items()};expected={n:o for n,o in expected.items() if o is not None};expected.update(replacements)
  commands=['start'];admin_symbolic=ag.symbolic_refs()
  for n,o in current.items():
   if n in admin_symbolic:continue
   if n not in expected:commands.append('delete '+n+' '+o)
   elif expected[n]!=o:commands.append('update '+n+' '+expected[n]+' '+o)
  for n,o in expected.items():
   if n not in current:commands.append('create '+n+' '+o)
  commands+=['prepare','commit'];ag.run('update-ref','--stdin',data=('\n'.join(commands)+'\n').encode());all_expected_refs[admin]=expected
 index_changes=rewrite_metadata_files(stage,mapped,sg,indexes,drop)
 # Every retained object including unrelated unreachable blobs goes into a full pack.
 prefix=str(stage/'objects/pack/pack')
 packed=sg.run('pack-objects','--non-empty',prefix,data=('\n'.join(sorted(desired))+'\n').encode()).stdout.decode().strip()
 if not packed:raise RuntimeError('No full pack produced')
 pack=stage/'objects/pack'/('pack-'+packed+'.pack');idx=pack.with_suffix('.idx')
 isolated=Git(repo,stage,isolate=True)
 isolated.run('verify-pack',str(idx))
 finalinv=isolated.inventory()
 if set(finalinv)!=desired:raise RuntimeError('Independent final object inventory differs from exact retained set')
 expected_blobs={o for o,k in inv.items()if k=='blob'and o not in drop}
 if {o for o,k in finalinv.items()if k=='blob'}!=expected_blobs:raise RuntimeError('Non-target blob identities differ')
 newdata=metadata(isolated,finalinv);newmissing=check_graph(finalinv,newdata)
 baseline_pair={(a,b)for a,b,_ in baseline_missing}
 if any((a,b)not in baseline_pair for a,b,_ in newmissing):raise RuntimeError('New missing metadata link in standalone replacement')
 expected_refs={n:o for n,o in newrefs.items()if o is not None}
 if admin_refs(repo,stage,isolate=True)!=all_expected_refs:raise RuntimeError('Replacement main/linked-worktree refs differ')
 # References to old commits can resolve via native Git replacement refs; physical
 # integrity verification above deliberately disables replacement interpretation.
 fsck=isolated.run('fsck','--full','--no-reflogs',check=False)
 (out/'replacement-fsck.txt').write_bytes(fsck.stdout+fsck.stderr)
 if fsck.returncode:raise RuntimeError('Standalone git fsck failed; inspect replacement-fsck.txt; original untouched')
 maps={'scope_sha256':scopehash,'old_to_new_commits':{o:n for o,n in changed.items()if inv[o]=='commit'},'old_to_new_trees':{o:n for o,n in changed.items()if inv[o]=='tree'},'old_to_new_tags':{o:n for o,n in changed.items()if inv[o]=='tag'},'removed_blob_oids':sorted(drop&set(inv)),'refs':{n:{'old':o,'new':newrefs[n]}for n,o in refs.items()if newrefs[n]!=o},'native_replace_refs_added':replacements,'signature_metadata_removed_on_changed_objects':sig,'index_changes':index_changes,'fixed_scope_isolated_issues':issues,'conflict_data_isolated':sorted(conflict),'limits':['Old data bytes cannot be restored by ID mapping.','Only changed commits receive native replace refs. Tree/ref mappings are explicit JSON.','Unknown GitAI archive consumers are not silently rewritten; use this mapping for old identity lookup.','Working-tree files were not reset, checked out, cleaned, stashed or edited.']}
 dump(out/'ID-MAPPINGS.json',maps)
 report={'status':'independently_verified_replacement_not_activated','scope_sha256':scopehash,'old_objects':len(inv),'new_objects':len(finalinv),'non_target_blob_count_preserved':len(expected_blobs),'removed_data_count':len(drop&set(inv)),'changed_commit_count':len(maps['old_to_new_commits']),'changed_tree_count':len(maps['old_to_new_trees']),'pack_sha256':sha(pack),'maps_sha256':sha(out/'ID-MAPPINGS.json'),'original_refs':refs,'replacement_refs':expected_refs,'all_original_admin_refs':allrefs,'all_replacement_admin_refs':all_expected_refs}
 dump(out/'VERIFICATION.json',report)
 # No write to original .git has occurred. CAS includes all project Git metadata
 # (GitAI included), refs, index/HEAD and the full physical-object identity set.
 if fingerprint(common)!=before or g.inventory()!=inv or admin_refs(repo,common)!=allrefs:raise RuntimeError('Git changed during preparation. Replacement retained for inspection; original not modified. Stop competing writer and rerun with fresh work directory.')
 validate_environment(g)
 if (repo/'handover').is_symlink():raise RuntimeError('handover is a symlink; choose a real project handover directory before activation.')
 handover=repo/'handover'/('git-cleanup-'+time.strftime('%Y%m%dT%H%M%SZ',time.gmtime()))
 handover.mkdir(parents=True,exist_ok=False)
 for name in ('preflight.json','ID-MAPPINGS.json','VERIFICATION.json','replacement-fsck.txt'):shutil.copy2(out/name,handover/name)
 shutil.copy2(scopepath,handover/'APPROVED-SCOPE.json')
 (handover/'RECOVERY.md').write_text('# Git cleanup identity recovery\n\nRead ID-MAPPINGS.json for old-to-new commit/tree/ref identities. Native refs/replace entries allow ordinary Git old-commit navigation where supported; GIT_NO_REPLACE_OBJECTS=1 exposes real stored identities. Deleted test data is not restored. Old snapshot replay requiring deleted data is intentionally non-migratable. Current working-tree source remains unchanged. Update the project CURRENT-HANDOFF/CURRENT-RECOVERY navigation to this actual receipt; this local script does not claim it updated Drive.\n')
 # A final CAS after handover creation catches background GitAI writers too.
 if fingerprint(common)!=before or g.inventory()!=inv or admin_refs(repo,common)!=allrefs:raise RuntimeError('Git writer changed original after handover receipt. No activation occurred.')
 original_files=file_manifest(common);dump(handover/'ORIGINAL-FILES.json',original_files)
 if fingerprint(common)!=before or g.inventory()!=inv or admin_refs(repo,common)!=allrefs:raise RuntimeError('Git changed during original-file manifest capture; no activation.')
 old=common.parent/('.git-cleanup-old-'+out.name);new=common.parent/('.git-cleanup-new-'+out.name)
 if old.exists()or new.exists():raise RuntimeError('Activation backup name collision')
 journal=handover/'TRANSACTION.json';j={'phase':'prepared','original':str(common),'old_backup':str(old),'new_candidate':str(new),'stage':str(stage),'scope_sha256':scopehash,'handover':str(handover),'original_files_manifest_sha256':sha(handover/'ORIGINAL-FILES.json'),'original_metadata_fingerprint':before,'replacement_metadata_fingerprint':fingerprint(stage),'original_inventory_sha256':hashlib.sha256(json.dumps(inv,sort_keys=True).encode()).hexdigest(),'replacement_inventory_sha256':hashlib.sha256(json.dumps(finalinv,sort_keys=True).encode()).hexdigest()};dump(journal,j)
 os.rename(stage,new);syncdir(common.parent);j['phase']='candidate_sibling';dump(journal,j)
 os.rename(common,old);syncdir(common.parent);j['phase']='original_renamed';dump(journal,j)
 try:os.rename(new,common);syncdir(common.parent)
 except BaseException:
  os.rename(old,common);syncdir(common.parent);j['phase']='rolled_back';dump(journal,j);raise
 j['phase']='activated_backup_retained';dump(journal,j)
 activated=Git(repo,common)
 if activated.inventory()!=finalinv or admin_refs(repo,common)!=all_expected_refs:raise RuntimeError('Activated verification failed; OLD BACKUP RETAINED. Do not remove it; use transaction recovery.')
 # No application runs or Git writers may resume before this point. The old
 # store is now redundant except for the specifically approved removed data.
 report['status']='activated_verified';report['handover']=str(handover);dump(handover/'VERIFICATION.json',report)
 j['phase']='verified_before_irreversible_old_store_removal';dump(journal,j)
 durable_tree(common);durable_tree(handover);syncdir(repo)
 verify_old_remaining(old,original_files)
 shutil.rmtree(old);syncdir(common.parent);j['phase']='completed_old_store_removed';dump(journal,j)
 remaining=sorted(((fixed_blobs|rewrite|fixed_trees)&set(finalinv)))
 report['status']='partial' if remaining else 'completed';report['remaining_approved_oids']=remaining;report['current_head']=activated.run('rev-parse','HEAD').stdout.decode().strip();report['git_directory_allocated_bytes']=allocated_bytes(common);report['git_allocated_difference_bytes']=before_allocated-report['git_directory_allocated_bytes'];report['git_directory_bytes_logical']=sum(p.stat().st_size for p in common.rglob('*')if p.is_file()and not p.is_symlink());dump(handover/'VERIFICATION.json',report)
 print(json.dumps({'status':report['status'],'remaining_approved_oids':remaining,'handover':str(handover),'head':report['current_head'],'removed_data':len(drop&set(inv)),'isolated_fixed_scope':bool(issues),'isolated_conflict_data':sorted(conflict)},ensure_ascii=False),flush=True)

def recover(args):
 journal=pathlib.Path(args.journal).resolve();j=json.loads(journal.read_text())
 if not args.exclusive_writers_stopped:raise RuntimeError('Recovery also requires exclusive Git-writer maintenance window.')
 original=pathlib.Path(j['original']);old=pathlib.Path(j['old_backup']);candidate=pathlib.Path(j['new_candidate']);repo=original.parent
 if original.name!='.git' or old.parent!=repo or candidate.parent!=repo or not old.name.startswith('.git-cleanup-old-') or not candidate.name.startswith('.git-cleanup-new-'):raise RuntimeError('Invalid transaction paths')
 if args.finish_retirement:
  if args.confirm!=j['scope_sha256']:raise RuntimeError('Finish retirement requires original approved scope SHA.')
  if not original.exists() or fingerprint(original)!=j['replacement_metadata_fingerprint'] or hashlib.sha256(json.dumps(Git(repo,original).inventory(),sort_keys=True).encode()).hexdigest()!=j['replacement_inventory_sha256']:raise RuntimeError('Active replacement differs; no retirement.')
  durable_tree(original);durable_tree(journal.parent);syncdir(repo)
  if old.exists():
   m=journal.parent/'ORIGINAL-FILES.json'
   if sha(m)!=j['original_files_manifest_sha256']:raise RuntimeError('Original file manifest changed; no retirement')
   verify_old_remaining(old,json.loads(m.read_text()));shutil.rmtree(old);syncdir(repo)
  j['phase']='completed_old_store_removed_by_recovery';dump(journal,j);print('Verified active replacement; old transaction store retired.');return
 if not old.exists():
  if original.exists():print('Original path exists and no backup remains; no rollback performed. Read transaction phase and verification receipt.');return
  raise RuntimeError('Both original and backup absent; no automatic recovery possible.')
 def matches(path,kind):
  g=Git(repo,path);validate_environment(g)
  return fingerprint(path)==j[kind+'_metadata_fingerprint'] and hashlib.sha256(json.dumps(g.inventory(),sort_keys=True).encode()).hexdigest()==j[kind+'_inventory_sha256']
 if not matches(old,'original'):raise RuntimeError('Backup changed; no automatic rollback.')
 if original.exists():
  if not matches(original,'replacement'):raise RuntimeError('Active Git changed since activation; no rollback that might discard newer work.')
  if candidate.exists():raise RuntimeError('Candidate destination occupied; leave all stores untouched.')
  os.rename(original,candidate);syncdir(repo)
 os.rename(old,original);syncdir(repo);j['phase']='recovered_original_replacement_retained';dump(journal,j)
 print(json.dumps({'status':'rolled_back_original_git','replacement_retained':str(candidate),'journal':str(journal)}))

def main():
 global GIT
 p=argparse.ArgumentParser();p.add_argument('--git',default='/usr/bin/git');p.add_argument('mode',choices=['preflight','apply','recover']);p.add_argument('--repo');p.add_argument('--scope');p.add_argument('--journal');p.add_argument('--finish-retirement',action='store_true');p.add_argument('--work-dir');p.add_argument('--confirm');p.add_argument('--exclusive-writers-stopped',action='store_true');a=p.parse_args();GIT=str(pathlib.Path(a.git).resolve())
 if a.mode=='recover':
  if not a.journal:p.error('recover requires --journal')
  recover(a)
 else:
  if not a.repo or not a.scope:p.error('preflight/apply require --repo and --scope')
  execute(a)
if __name__=='__main__':
 try:main()
 except Exception as e:print('STOPPED WITHOUT ASSUMING SUCCESS: '+str(e),file=sys.stderr);sys.exit(1)
