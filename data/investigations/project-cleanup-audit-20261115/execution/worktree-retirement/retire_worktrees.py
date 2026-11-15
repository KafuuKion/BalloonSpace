#!/usr/bin/env python3
"""Plan by default; migrate payloads to project __deprecated before Git removal.
Run --help. A plan is a point-in-time precondition, not permission to execute.
"""
import argparse, ctypes, datetime, errno, hashlib, json, os, pathlib, shutil, subprocess, sys
ROOT=pathlib.Path('~/Documents/Dev/BalloonSpace')
TOP=ROOT/'data/investigations/project-cleanup-audit-20261115'
DEST=ROOT/'__deprecated/project-cleanup-20261115/worktree-retirement'
GATES=TOP/'PRESERVATION-GATES.json'
CAND=pathlib.Path('~/Documents/Codex/2026-10-03/task/recovered-native/candidate')
BARE=pathlib.Path('~/Documents/Codex/2026-10-03/task/recovered-native/bundle-readback.git')
PATCH=pathlib.Path('~/Documents/Codex/2026-10-03/task/recovered-native/patch-readback')
GIT='/usr/bin/git'; ENV=dict(os.environ,GIT_OPTIONAL_LOCKS='0',GIT_NO_REPLACE_OBJECTS='1')
def cmd(*args): return subprocess.check_output(list(map(str,args)),env=ENV,stderr=subprocess.PIPE)
def git(p,*args):return cmd(GIT,'-C',p,*args)
def meta(p):
 s=os.lstat(p);return {'dev':s.st_dev,'ino':s.st_ino,'mode':s.st_mode,'size':s.st_size,'mtime_ns':s.st_mtime_ns}
def status(p):return git(p,'status','--porcelain=v1','--untracked-files=all')
def top(p):return {x.name:meta(x) for x in sorted(p.iterdir()) if x.name!='.git'}
def parse_list(raw):
 rows=[]
 for block in raw.decode().strip().split('\n\n'):
  d={}
  for line in block.splitlines():
   k,_,v=line.partition(' ');d[k]=v
  if d:rows.append(d)
 return rows
def proc_scan(paths=()):
 try:p=subprocess.run(['/bin/ps','-axo','pid=,command='],capture_output=True,text=True)
 except OSError as e:return {'available':False,'error':str(e),'matches':[]}
 if p.returncode:return {'available':False,'error':p.stderr.strip(),'matches':[]}
 roots=[str(p).rstrip('/') for p in paths]
 writers=('swift-frontend','swift build','BalloonSpaceSVGFuture','BalloonSpaceApp','xcodebuild')
 me=os.getpid(); matches=[]
 for line in p.stdout.splitlines():
  pair=line.strip().split(None,1)
  if len(pair)<2:continue
  pid,command=pair
  if int(pid)==me or int(pid)==os.getppid():continue
  if any(root in command for root in roots) and any(t in command for t in writers):matches.append({'pid':int(pid),'command':command[:1000]})
 return {'available':True,'matches':matches}
def open_handles(paths):
 # Read-only global open-file scan: match only the exact project worktree roots.
 try:p=subprocess.run(['/usr/sbin/lsof','-n','-Fpn'],capture_output=True,text=True)
 except OSError as e:return {'available':False,'error':str(e),'matches':[]}
 if p.returncode!=0:return {'available':False,'error':p.stderr[-2000:],'matches':[]}
 roots=[str(x).rstrip('/') for x in paths];pid=None;matches=[]
 for line in p.stdout.splitlines():
  if line.startswith('p'):
   try:pid=int(line[1:])
   except ValueError:pid=None
  elif line.startswith('n') and pid not in (os.getpid(),os.getppid()):
   name=line[1:]
   if any(name==x or name.startswith(x+'/') for x in roots):matches.append({'pid':pid,'path':name})
 return {'available':True,'matches':matches}
def head(p):return git(p,'rev-parse','HEAD').decode().strip()
def plan():
 w=json.loads((TOP/'worktrees-review.json').read_text()); old=json.loads((TOP/'codex-additional-worktree-roots.json').read_text()); old=[pathlib.Path(x) for x in old]
 attached=[pathlib.Path(x['path']) for x in w['physical_worktrees'] if x['path']!=str(ROOT)]
 for p in attached:
  if not p.is_dir():raise RuntimeError('missing audited tree '+str(p))
 expected={x['path']:x['head'] for x in w['physical_worktrees'] if x['path']!=str(ROOT)}
 octtrees=[p for p in old if p!=BARE and p!=CAND]+[PATCH]
 paths=attached+octtrees+[CAND]
 if len(set(paths))!=len(paths):raise RuntimeError('duplicate tree')
 for p in paths:
  for q in paths:
   if p!=q and p in q.parents:raise RuntimeError('nested trees '+str(p)+' '+str(q))
 entries=[]
 for i,p in enumerate(paths):
  s=status(p);h=head(p)
  if str(p) in expected and h!=expected[str(p)]:raise RuntimeError('HEAD drift from audited identity '+str(p))
  dot=p/'.git'; link=dot.read_text() if dot.is_file() else '(directory)'
  group='main-attached' if p in attached else ('oct03-primary' if p==CAND else 'oct03-attached')
  admin=None
  if dot.is_file():
   if not link.startswith('gitdir: '):raise RuntimeError('unexpected gitfile '+str(dot))
   admin=pathlib.Path(link.strip()[8:]);admin=(p/admin).resolve() if not admin.is_absolute() else admin.resolve()
   if not admin.is_dir():raise RuntimeError('missing admin '+str(admin))
  entries.append({'admin':str(admin) if admin else None,'admin_meta':meta(admin) if admin else None,'id':f'{i:02d}-{p.parent.name}-{p.name}','path':str(p),'group':group,'head':h,'git_pointer':link,'status_sha256':hashlib.sha256(s).hexdigest(),'status_count':len(s.splitlines()),'entries':top(p),'dot_git':meta(dot)})
  print('planned',i+1,'/',len(paths),p,file=sys.stderr,flush=True)
 main_list=parse_list(git(ROOT,'worktree','list','--porcelain')); absent=[r for r in main_list if 'prunable' in r]
 moved_old={str(pathlib.Path('~/.codex/worktrees')/p.parent.name/'BalloonSpace') for p in attached if '/.codex/worktrees/__deprecated/' in str(p)}
 missing=[r for r in absent if r['worktree'] not in moved_old]
 if len(moved_old)!=6 or len(missing)!=28:raise RuntimeError('unexpected prunable inventory: moved=%d absent=%d'%(len(moved_old),len(missing)))
 adminroot=ROOT/'.git/worktrees'; admins=[]
 for d in sorted(adminroot.iterdir()):
  g=d/'gitdir'
  if not g.is_file():continue
  ref=g.read_text().strip();tree=str(pathlib.Path(ref).parent)
  if tree in {r['worktree'] for r in missing}:admins.append({'name':d.name,'path':str(d),'gitdir':ref})
 if len(admins)!=len(missing):raise RuntimeError('admin mapping incomplete')
 # The bare store is moved as a complete recoverable payload, not deleted.
 if not BARE.is_dir():raise RuntimeError('missing bare store')
 return {'version':1,'created':datetime.datetime.now().astimezone().isoformat(),'main_head':head(ROOT),'entries':entries,'absent_prunable':missing,'absent_admins':admins,'bare':{'path':str(BARE),'meta':meta(BARE)},'process_observation':proc_scan(),'notes':['No payload moves during plan','status hash captures path/state, not file bytes','execution requires successful process scan and preservation gates']}
def journal(rec):
 with (DEST/'journal.jsonl').open('a') as f:
  f.write(json.dumps({'at':datetime.datetime.now().astimezone().isoformat(),**rec},ensure_ascii=False)+'\n');f.flush();os.fsync(f.fileno())
def exclusive_rename(src,dst):
 # Darwin renamex_np(RENAME_EXCL) is atomic no-clobber, including directories.
 if sys.platform!='darwin':raise RuntimeError('Darwin no-clobber rename required')
 libc=ctypes.CDLL(None,use_errno=True);fn=libc.renamex_np;fn.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_uint];fn.restype=ctypes.c_int
 if fn(os.fsencode(src),os.fsencode(dst),4)!=0:
  e=ctypes.get_errno();raise OSError(e,os.strerror(e),str(src))
def move(src,dst,expected):
 if meta(src)!=expected:raise RuntimeError('metadata drift '+str(src))
 if os.path.lexists(dst):raise RuntimeError('destination exists '+str(dst))
 journal({'action':'rename_intent','from':str(src),'to':str(dst),'metadata':expected})
 exclusive_rename(src,dst)
 if meta(dst)!=expected:raise RuntimeError('post-rename metadata mismatch '+str(dst))
 journal({'action':'rename_complete','from':str(src),'to':str(dst),'metadata':expected})
def inventory(d):
 out={}
 for base,dirs,files in os.walk(d,followlinks=False):
  for n in dirs+files:
   p=pathlib.Path(base)/n;s=os.lstat(p);out[str(p.relative_to(d))]=[s.st_mode,s.st_size,s.st_mtime_ns,os.readlink(p) if p.is_symlink() else None]
 return out
def execute(pl):
 if not GATES.is_file():raise RuntimeError('missing gates '+str(GATES))
 g=json.loads(GATES.read_text())
 if g.get('source_1517_verified') is not True or g.get('historical_experiments_preserved') is not True:raise RuntimeError('preservation gates not both true')
 if DEST.exists():raise RuntimeError('destination exists; inspect journal and replan; no automatic resume')
 if head(ROOT)!=pl['main_head']:raise RuntimeError('main HEAD drift')
 scan=proc_scan([e['path'] for e in pl['entries']])
 if not scan['available']:raise RuntimeError('process check unavailable: '+scan['error'])
 if scan['matches']:raise RuntimeError('possible active processes '+json.dumps(scan['matches']))
 handles=open_handles([e['path'] for e in pl['entries']]+[str(BARE)])
 if not handles['available']:raise RuntimeError('open handle check unavailable: '+handles['error'])
 # Open read-only editor/index handles are recorded; they do not imply a writer.
 # Actual builds/runtimes tied to these roots are checked above.
 if ROOT.stat().st_dev!=BARE.stat().st_dev:raise RuntimeError('different filesystem, rename cannot be atomic')
 # Preflight every worktree before the first mutation, including the complete top-level set.
 for e in pl['entries']:
  p=pathlib.Path(e['path'])
  if p.stat().st_dev!=ROOT.stat().st_dev or head(p)!=e['head'] or meta(p/'.git')!=e['dot_git'] or (e['admin'] and meta(e['admin'])!=e['admin_meta']) or top(p)!=e['entries'] or hashlib.sha256(status(p)).hexdigest()!=e['status_sha256']:raise RuntimeError('worktree changed '+str(p))
 if meta(BARE)!=pl['bare']['meta']:raise RuntimeError('bare changed')
 cur=parse_list(git(ROOT,'worktree','list','--porcelain'))
 if {(x['worktree'],x.get('HEAD')) for x in cur if 'prunable' in x}!={(x['worktree'],x.get('HEAD')) for x in pl['absent_prunable']}|{('~/.codex/worktrees/'+pathlib.Path(e['path']).parent.name+'/BalloonSpace',e['head']) for e in pl['entries'] if '/.codex/worktrees/__deprecated/' in e['path']}:raise RuntimeError('prunable inventory changed')
 DEST.mkdir(parents=True);(DEST/'receipts').mkdir();(DEST/'admin-snapshots').mkdir();(DEST/'payloads').mkdir()
 journal({'action':'begin','main_head':pl['main_head'],'gates':g,'process_observation':scan,'open_handle_observation':handles})
 # Snapshots preserve admin details before Git removes registrations.
 admin_items=[{'path':a['path'],'name':'absent-'+a['name']} for a in pl['absent_admins']]+[{'path':e['admin'],'name':'active-'+e['id']} for e in pl['entries'] if e['admin']]
 for a in admin_items:
  src=pathlib.Path(a['path']);dst=DEST/'admin-snapshots'/a['name'];before=inventory(src)
  journal({'action':'admin_snapshot_intent','source':str(src),'destination':str(dst)})
  shutil.copytree(src,dst,symlinks=True,copy_function=shutil.copy2)
  if inventory(src)!=before or inventory(dst)!=before:raise RuntimeError('admin snapshot changed or mismatch '+str(src))
  journal({'action':'admin_snapshot_complete','source':str(src),'destination':str(dst),'members':len(before)})
 for e in pl['entries']:
  p=pathlib.Path(e['path']);d=DEST/'payloads'/e['id'];d.mkdir()
  s=status(p); receipt={'path':str(p),'head':e['head'],'git_pointer':e['git_pointer'],'status_porcelain':s.decode('utf-8','surrogateescape'),'top_level':e['entries']}
  (DEST/'receipts'/(e['id']+'.json')).write_text(json.dumps(receipt,ensure_ascii=True,indent=2)+'\n')
  if '/.codex/worktrees/__deprecated/' in str(p):
   journal({'action':'repair_intent','path':str(p)});git(ROOT,'worktree','repair',p);journal({'action':'repair_complete','path':str(p)})
  # Explicit top-level names are checked again immediately before each move.
  for name,m in e['entries'].items():move(p/name,d/name,m)
  if sorted(x.name for x in p.iterdir())!=['.git']:raise RuntimeError('new or leftover worktree content '+str(p))
  if e['group']=='oct03-primary':
   # Last candidate tree: preserve the entire independent object/admin store.
   move(p/'.git',d/'retired-common-git',meta(p/'.git'))
   p.rmdir()
  else:
   controller=ROOT if e['group']=='main-attached' else (BARE if p==PATCH else CAND)
   journal({'action':'worktree_remove_intent','path':str(p),'controller':str(controller)})
   git(controller,'worktree','remove','--force',p)
   journal({'action':'worktree_remove_complete','path':str(p)})
 # Bare database follows its one linked checkout; its bytes are renamed whole.
 move(BARE,DEST/'payloads'/'oct03-bare-git',meta(BARE))
 current=parse_list(git(ROOT,'worktree','list','--porcelain'))
 if {(x['worktree'],x.get('HEAD')) for x in current if 'prunable' in x}!={(x['worktree'],x.get('HEAD')) for x in pl['absent_prunable']}:raise RuntimeError('prune set differs from approved plan')
 journal({'action':'prune_intent','count':len(pl['absent_prunable'])})
 git(ROOT,'worktree','prune','--expire','now','--verbose')
 journal({'action':'prune_complete','count':len(pl['absent_prunable'])})
 journal({'action':'complete','main_worktrees':parse_list(git(ROOT,'worktree','list','--porcelain'))})
def main():
 ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('--execute',action='store_true');ap.add_argument('--plan-file',type=pathlib.Path,help='JSON created by the default read-only plan');a=ap.parse_args()
 if not a.execute:
  print(json.dumps(plan(),ensure_ascii=False,indent=2));return
 if not a.plan_file:ap.error('--execute requires --plan-file')
 execute(json.loads(a.plan_file.read_text()))
if __name__=='__main__':main()
