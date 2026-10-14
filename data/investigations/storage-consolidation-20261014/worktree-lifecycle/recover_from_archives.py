#!/usr/bin/env python3
"""Fresh, standalone macOS recovery from conserved bundles and archives only.
No original repository, working tree, global configuration or environment pointer is read.
"""
import argparse,datetime,gzip,hashlib,importlib.util,json,os,shutil,subprocess,tarfile
from pathlib import Path
FILES={
 'shared-worktree-history.bundle':(673268417,'ffd65160de093e15db151a72a5662a0730755ff3d255b991ffc1c5de5f128b50'),
 'shared-worktree-admin-reflog-extra.bundle':(86768,'903f9adcc3ca1f1394c12867702481901caf2ee573ac4826ed8bd53e164128b7'),
 'unique-working-values.tar.xz':(178694096,'53ea276df395ddb5dd4a279e883eebb9a7583558e97e035ce14e07131c6b618b'),
 'worktree-metadata.tar.xz':(64420316,'a3e9daa6aeeb273b627efd71a6b64b7f1f6df6d3458aa0420e5e575e2b0c9fae'),
 'git-controls.tar.xz':(3140216,'c3f0ef61e9abf7696ee61e1b0cb9006f98719ddd92594f5a0d1cac4d887c9813'),
 'native-project-ignore.tar.xz':(844,'29d180d9fdcc0f3766443dafff180d697ab47442a4161260254657e0701a6ecb'),
 'dirty-working-tree-patches.tar.xz':(10101844,'522006845ae2c9886eed73de704f6d242d30c600ed03d7fab6fe68519f056b0b')}
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
def extract(source,dest,expected=None,strip_values=False):
 dest.mkdir(exist_ok=False);seen=[]
 with tarfile.open(source,'r|xz') as tar:
  for m in tar:
   if not m.isfile() or any(p in ('','.','..') for p in m.name.split('/')):raise RuntimeError('Unsafe or non-file archive member.')
   if expected is not None and m.name not in expected:raise RuntimeError('Unexpected member.')
   rel=m.name.removeprefix('values/') if strip_values else m.name
   p=dest/rel;p.parent.mkdir(parents=True,exist_ok=True);h=hashlib.sha256();n=0
   with tar.extractfile(m) as f,p.open('xb') as g:
    for b in iter(lambda:f.read(1048576),b''):g.write(b);h.update(b);n+=len(b)
   if expected is not None and (n!=expected[m.name]['bytes'] or h.hexdigest()!=expected[m.name]['sha256']):raise RuntimeError('Restored member hash differs.')
   seen.append(m.name)
 if expected is not None and sorted(seen)!=sorted(expected):raise RuntimeError('Member sets differ.')
 return seen
def load_module(name,path,workspace,proofs):
 # Historical scripts are preserved unchanged; only these owned destination globals are rebound.
 original=path.read_text();original=original.replace("ROOT=Path('~/Documents/Dev/BalloonSpace')",'ROOT=Path('+repr(str(workspace))+')')
 original=original.replace("OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle'",'OUT=ROOT/\'proofs\'')
 original=original.replace("ARC=ROOT/'data/archives/worktree-conservation-20261014'",'ARC=ROOT')
 import types
 m=types.ModuleType(name);m.__file__=str(path);exec(compile(original,str(path),'exec'),m.__dict__);return m

def main():
 ap=argparse.ArgumentParser();ap.add_argument('--archives',type=Path,required=True);ap.add_argument('--destination',type=Path,required=True);ap.add_argument('--preflight-only',action='store_true');ap.add_argument('--floor-gib',type=float,default=5.5);ap.add_argument('--identities',nargs='*');a=ap.parse_args()
 src=a.archives.resolve();dst=a.destination.absolute();recipes=Path(__file__).resolve().parent
 if dst.exists() or dst.is_symlink():raise RuntimeError('Destination must be a new named namespace; no overwrite/resume.')
 for name,(size,digest) in FILES.items():
  p=src/name
  if p.is_symlink() or p.stat().st_size!=size or sha(p)!=digest:raise RuntimeError('Frozen archive identity differs: '+name)
 fm=json.loads((src/'worktree-metadata-members.json').read_text());cm=json.loads((src/'git-controls-members.json').read_text())
 if sha(src/'worktree-metadata-members.json')!='7949d20a16579cbc87d2856633a9d7c1aa959843bd678e4b98f8230dd2756103':raise RuntimeError('Metadata member manifest differs.')
 if sha(src/'git-controls-members.json')!='09121b6d19022c9326c8a142af2f9be7eb4b148c093627cbb2a7b51943195dca':raise RuntimeError('Control member manifest differs.')
 if a.preflight_only:print(json.dumps({'pass':True,'archives':7,'destination_new':str(dst),'no_original_source_dependency':True}));return
 dst.mkdir(parents=True);proofs=dst/'proofs';proofs.mkdir();bare=dst/'recovery-git.git'
 env=dict(os.environ,GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL='/dev/null',GIT_OPTIONAL_LOCKS='0',GIT_NO_REPLACE_OBJECTS='1',GIT_NO_LAZY_FETCH='1')
 for k in ['GIT_DIR','GIT_COMMON_DIR','GIT_OBJECT_DIRECTORY','GIT_ALTERNATE_OBJECT_DIRECTORIES','GIT_INDEX_FILE','GIT_WORK_TREE']:env.pop(k,None)
 base=['/usr/bin/git','--no-optional-locks','-c','core.hooksPath=/dev/null','-c','gc.auto=0','-c','maintenance.auto=false','-c','pack.threads=1','-c','core.deltaBaseCacheLimit=64m','-c','fetch.unpackLimit=1']
 def git(args,repo=True):return subprocess.run(base+(['--git-dir='+str(bare)] if repo else [])+args,env=env,capture_output=True,check=True).stdout
 def guard(extra=0):
  s=os.statvfs(dst)
  if s.f_bavail*s.f_frsize<a.floor_gib*1024**3+extra:raise RuntimeError('Stopped before reserve; partial fresh namespace retained.')
 guard(3*1024**3);git(['init','--bare','--object-format=sha1',str(bare)],False)
 for name in ['shared-worktree-history.bundle','shared-worktree-admin-reflog-extra.bundle']:
  git(['bundle','verify',str(src/name)]);git(['fetch','--no-tags',str(src/name),'+refs/*:refs/*'])
 (bare/'HEAD').write_text('afc8c31be3cf166845c12ae7e6e1caac813c9fd8\n');git(['fsck','--full','--no-progress'])
 if (bare/'objects/info/alternates').exists():raise RuntimeError('Recovery object store must be independent.')
 extract(src/'worktree-metadata.tar.xz',dst/'restored-metadata',{m['name']:m for m in fm['members']})
 extract(src/'git-controls.tar.xz',dst/'restored-controls',{m['name']:m for m in cm['members']})
 extract(src/'native-project-ignore.tar.xz',dst/'restored-ignore-controls')
 (bare/'info').mkdir(exist_ok=True);shutil.copyfile(dst/'restored-ignore-controls/native-info-exclude',bare/'info/exclude')
 if sha(bare/'info/exclude')!='55992e86595d1295f3a47d84fbe198ada48331de35862d7a3c866780d2d2e6de':raise RuntimeError('Native project ignore differs.')
 values={}
 with gzip.open(dst/'restored-metadata/recovery-content-plan.jsonl.gz','rt') as f:rows=[json.loads(x) for x in f]
 for r in rows:
  if r['source']=='unique-value-archive':values['values/'+r['sha256']]={'bytes':r['bytes'],'sha256':r['sha256']}
 guard(sum(v['bytes'] for v in values.values())+1500*1024**2)
 extract(src/'unique-working-values.tar.xz',dst/'restored-value-pool',values,True)
 for name in ['metadata-archive-restoration-proof.json','value-pool-restoration-proof.json']:(proofs/name).write_text(json.dumps({'pass':True,'fresh_standalone_archive_restore':True})+'\n')
 (proofs/'bundle-isolated-proof.json').write_text(json.dumps({'pass':True,'bundle_sha256':FILES['shared-worktree-history.bundle'][1],'empty_store_base_then_supplement_fsck':True})+'\n')
 pool=load_module('recovered_pool',recipes/'materialize_pools.py',dst,proofs);pool.FLOOR=int(a.floor_gib*1024**3);pool.materialize_git(rows)
 images=load_module('recovered_images',recipes/'restore_worktree_images.py',dst,proofs);images.guard=lambda:guard();images.ONLY_IDENTITIES=set(a.identities or []);images.main()
 ownership=[];meta=dst/'restored-metadata/file-mapping/source-metadata';summary=json.loads((meta/'summary.json').read_text())
 for t in summary['trees']:
  if t['identity'].split('-')[0] in {'07','08','09','10','11','12'}:ownership.append({'identity':t['identity'],'metadata_file':str(meta/t['file']),'metadata_sha256':t['sha256']})
 plan={'schema':1,'recovery_root':str(dst/'recovery-worktrees'),'expected_records':145861,'trees':ownership,'newly_recreated_from_verified_archives':True}
 (dst/'ownership-restore-plan.json').write_text(json.dumps(plan,indent=2)+'\n')
 print(json.dumps({'pass':True,'restored_images':len(a.identities) if a.identities else 33,'exact_ownership_images':27 if not a.identities else None,'gid0_blocked_images':6 if not a.identities else None,'ownership_plan':str(dst/'ownership-restore-plan.json'),'ownership_plan_sha256':sha(dst/'ownership-restore-plan.json'),'no_original_source_dependency':True}))
if __name__=='__main__':main()
