#!/usr/bin/env python3
"""Scoped no-follow metadata census for the BalloonSpace tree and registered worktrees."""
from __future__ import annotations
import collections, gzip, json, os, pathlib, stat, subprocess, sys, time

REPO=pathlib.Path('~/Documents/Dev/BalloonSpace')
OUT=REPO/'data/investigations/storage-consolidation-20261014/report/coverage'
SIBLING=REPO.parent/'BalloonSpace-data'
GIT='/usr/bin/git'
TOP=100
PER_DIR=10

def jline(f,obj): f.write(json.dumps(obj,ensure_ascii=False,separators=(',',':'))+'\n')
def kind(m):
 if stat.S_ISDIR(m): return 'directory'
 if stat.S_ISREG(m): return 'regular_file'
 if stat.S_ISLNK(m): return 'symlink'
 if stat.S_ISFIFO(m): return 'fifo'
 if stat.S_ISSOCK(m): return 'socket'
 if stat.S_ISCHR(m): return 'character_device'
 if stat.S_ISBLK(m): return 'block_device'
 return 'other'
def inode_key(s): return (s.st_dev,s.st_ino)
def fresh():
 return {'entries':0,'types':collections.Counter(),'logical_bytes':0,'allocated_path_bytes':0,'mtime_min_ns':None,'mtime_max_ns':None,'hardlink_paths':0,'hardlink_path_allocated_bytes':0,'files_top':[]}
def add_entry(a,typ,s,rel,root_id):
 a['entries']+=1;a['types'][typ]+=1
 if typ!='directory':
  a['logical_bytes']+=s.st_size
  allocated=getattr(s,'st_blocks',0)*512
  a['allocated_path_bytes']+=allocated
  if typ=='regular_file' and s.st_nlink>1:
   a['hardlink_paths']+=1;a['hardlink_path_allocated_bytes']+=allocated
  if typ=='regular_file':
   rec={'root_id':root_id,'path':rel,'bytes':s.st_size,'allocated_path_bytes':allocated,'mode':stat.S_IMODE(s.st_mode),'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'device':s.st_dev,'inode':s.st_ino,'nlink':s.st_nlink}
   a['files_top'].append(rec);a['files_top'].sort(key=lambda x:(-x['bytes'],x['path']))
   del a['files_top'][PER_DIR:]
 mt=s.st_mtime_ns
 a['mtime_min_ns']=mt if a['mtime_min_ns'] is None else min(a['mtime_min_ns'],mt)
 a['mtime_max_ns']=mt if a['mtime_max_ns'] is None else max(a['mtime_max_ns'],mt)
def combine(dst,src):
 dst['entries']+=src['entries'];dst['types'].update(src['types'])
 dst['logical_bytes']+=src['logical_bytes'];dst['allocated_path_bytes']+=src['allocated_path_bytes']
 dst['hardlink_paths']+=src['hardlink_paths'];dst['hardlink_path_allocated_bytes']+=src['hardlink_path_allocated_bytes']
 for k,fn in [('mtime_min_ns',min),('mtime_max_ns',max)]:
  x=src[k]
  if x is not None: dst[k]=x if dst[k] is None else fn(dst[k],x)
 dst['files_top'].extend(src['files_top']);dst['files_top'].sort(key=lambda x:(-x['bytes'],x['path']));del dst['files_top'][PER_DIR:]
def serialize(a):
 return {'recursive_entry_count':a['entries'],'recursive_type_counts':dict(sorted(a['types'].items())),
  'recursive_logical_bytes':a['logical_bytes'],'recursive_allocated_bytes_per_path':a['allocated_path_bytes'],
  'recursive_hardlink_path_count':a['hardlink_paths'],'recursive_hardlink_path_allocated_bytes':a['hardlink_path_allocated_bytes'],
  'recursive_mtime_min_ns':a['mtime_min_ns'],'recursive_mtime_max_ns':a['mtime_max_ns'],'largest_regular_files':a['files_top']}

def main():
 OUT.mkdir(parents=True,exist_ok=True)
 proc=subprocess.run([GIT,'--no-optional-locks','worktree','list','--porcelain'],cwd=REPO,text=True,capture_output=True,check=True)
 wt=[];cur={}
 for line in proc.stdout.splitlines():
  if line.startswith('worktree '):
   if cur: wt.append(cur)
   cur={'path':line[9:]}
  elif line.startswith('HEAD '): cur['head']=line[5:]
  elif line.startswith('branch '): cur['branch']=line[7:]
  elif line=='detached': cur['detached']=True
 if cur: wt.append(cur)
 repo_abs=os.path.abspath(REPO)
 selected=[];external=[]
 for e in wt:
  p=os.path.abspath(e['path'])
  if p==repo_abs: continue
  if p.startswith(repo_abs+os.sep):
   e['scope']='inside_project';selected.append(e)
  else:
   e['scope']='registered_project_worktree_exact_root_only';selected.append(e);external.append(e)
 exclude={os.path.abspath(e['path']) for e in selected}
 manifest=OUT/'entries.jsonl.gz';dirs=OUT/'directories.jsonl';roots=[];errors=[];total_inodes=set();global_top=[];global_unique_alloc=0;global_unique_logical=0
 with gzip.open(manifest,'wt',encoding='utf-8',compresslevel=5) as ef, dirs.open('w',encoding='utf-8') as df:
  def scan(root_id,root_path,scope,excluded_paths=None):
   ap=os.path.abspath(root_path);excluded_paths=excluded_paths or set();uniq=set();uniq_alloc=0;uniq_logical=0
   try: rs=os.lstat(root_path)
   except OSError as ex:
    errors.append({'root_id':root_id,'path':str(root_path),'error':repr(ex)})
    return {'root_id':root_id,'path':str(root_path),'scope':scope,'state':'unavailable','error':repr(ex)}
   root_stat=rs
   def walk(path,rel):
    nonlocal uniq_alloc,uniq_logical
    try: st=os.lstat(path)
    except OSError as ex:
     errors.append({'root_id':root_id,'path':str(path),'error':repr(ex)})
     return fresh()
    typ=kind(st.st_mode);agg=fresh();add_entry(agg,typ,st,rel,root_id)
    item={'root_id':root_id,'path':rel,'type':typ,'size_bytes':st.st_size,'allocated_bytes_per_path':getattr(st,'st_blocks',0)*512,'mode':stat.S_IMODE(st.st_mode),'uid':st.st_uid,'gid':st.st_gid,'mtime_ns':st.st_mtime_ns,'device':st.st_dev,'inode':st.st_ino,'nlink':st.st_nlink}
    if typ=='regular_file':
     ik=inode_key(st)
     if ik not in uniq: uniq.add(ik);uniq_alloc+=getattr(st,'st_blocks',0)*512;uniq_logical+=st.st_size
     global_top.append({k:item[k] for k in ('root_id','path','size_bytes','allocated_bytes_per_path','mode','uid','gid','mtime_ns','device','inode','nlink')})
     global_top.sort(key=lambda x:(-x['size_bytes'],x['root_id'],x['path']));del global_top[TOP:]
    jline(ef,item)
    if typ!='directory': return agg
    abs_path=os.path.abspath(path)
    excluded=abs_path in excluded_paths
    if excluded:
     row={'root_id':root_id,'path':rel,'scope':scope,'state':'excluded_registered_worktree_root','direct_entry_count':0,'direct_type_counts':{},'direct_logical_bytes':0,'direct_allocated_bytes_per_path':0,**serialize(fresh())}
     jline(df,row);return agg
    try: children=list(os.scandir(path))
    except OSError as ex:
     errors.append({'root_id':root_id,'path':str(path),'error':repr(ex)});children=[]
    direct=fresh();recursive=fresh()
    for ent in children:
     child_path=pathlib.Path(ent.path);child_rel=ent.name if rel=='.' else rel+'/'+ent.name
     try: cs=ent.stat(follow_symlinks=False)
     except OSError as ex:
      errors.append({'root_id':root_id,'path':str(child_path),'error':repr(ex)});continue
     ctyp=kind(cs.st_mode);add_entry(direct,ctyp,cs,child_rel,root_id)
     if ctyp=='directory':
      child_abs=os.path.abspath(child_path)
      if child_abs in excluded_paths:
       childagg=walk(child_path,child_rel)
      else:
       childagg=walk(child_path,child_rel)
      combine(recursive,childagg)
     else:
      childagg=fresh();add_entry(childagg,ctyp,cs,child_rel,root_id)
      jline(ef,{'root_id':root_id,'path':child_rel,'type':ctyp,'size_bytes':cs.st_size,'allocated_bytes_per_path':getattr(cs,'st_blocks',0)*512,'mode':stat.S_IMODE(cs.st_mode),'uid':cs.st_uid,'gid':cs.st_gid,'mtime_ns':cs.st_mtime_ns,'device':cs.st_dev,'inode':cs.st_ino,'nlink':cs.st_nlink})
      if ctyp=='regular_file':
       ik=inode_key(cs)
       if ik not in uniq:uniq.add(ik);uniq_alloc+=getattr(cs,'st_blocks',0)*512;uniq_logical+=cs.st_size
       global_top.append({'root_id':root_id,'path':child_rel,'size_bytes':cs.st_size,'allocated_bytes_per_path':getattr(cs,'st_blocks',0)*512,'mode':stat.S_IMODE(cs.st_mode),'uid':cs.st_uid,'gid':cs.st_gid,'mtime_ns':cs.st_mtime_ns,'device':cs.st_dev,'inode':cs.st_ino,'nlink':cs.st_nlink})
       global_top.sort(key=lambda x:(-x['size_bytes'],x['root_id'],x['path']));del global_top[TOP:]
      combine(recursive,childagg)
    # The directory itself is counted in the returned subtree aggregate, but not in payload bytes.
    subtree=fresh();add_entry(subtree,'directory',st,rel,root_id);combine(subtree,recursive)
    directrow={'direct_entry_count':sum(direct['types'].values()),'direct_type_counts':dict(sorted(direct['types'].items())),'direct_logical_bytes':direct['logical_bytes'],'direct_allocated_bytes_per_path':direct['allocated_path_bytes'],'direct_hardlink_path_count':direct['hardlink_paths'],'direct_hardlink_path_allocated_bytes':direct['hardlink_path_allocated_bytes'],'direct_mtime_min_ns':direct['mtime_min_ns'],'direct_mtime_max_ns':direct['mtime_max_ns'],'largest_direct_regular_files':direct['files_top']}
    row={'root_id':root_id,'path':rel,'scope':scope,'state':'scanned',**directrow,**serialize(subtree)}
    jline(df,row)
    return subtree
   aggregate=walk(pathlib.Path(root_path),'.')
   roots.append({'root_id':root_id,'path':str(root_path),'scope':scope,'state':'scanned','root_mode':stat.S_IMODE(root_stat.st_mode),'root_uid':root_stat.st_uid,'root_gid':root_stat.st_gid,'root_mtime_ns':root_stat.st_mtime_ns,'root_device':root_stat.st_dev,'root_inode':root_stat.st_ino,'unique_inode_logical_bytes':uniq_logical,'unique_inode_allocated_bytes':uniq_alloc,**serialize(aggregate)})
  # Project root walk excludes descendants of exact registered internal worktree roots; each is scanned below as its own root.
  scan('main-project',REPO,'main_project',exclude)
  for i,e in enumerate(selected,1):
   scan(f'registered-worktree-{i:02d}',pathlib.Path(e['path']),'registered_project_worktree')
 summary={'schema':1,'created_utc':time.strftime('%Y-%m-%dT%H:%M:%SZ',time.gmtime()),'scope':{'main_project':str(REPO),'external_sibling':str(SIBLING),'external_sibling_exists':os.path.lexists(SIBLING),'registered_git_worktrees_total_including_main':len(wt),'registered_project_worktrees_scanned':len(selected),'registered_worktrees_outside_main_project_scanned_as_exact_roots':[{'path':e['path'],'head':e.get('head'),'branch':e.get('branch'),'scope':'exact registered worktree only; no parent directories scanned'} for e in external],'internal_worktree_descendants_excluded_from_main_walk':sorted(exclude)},'method':{'no_file_contents_read':True,'no_file_hashes_computed':True,'no_symlinks_followed':True,'entry_manifest':'entries.jsonl.gz','directory_metrics':'directories.jsonl','logical_bytes':'sum of st_size for non-directory entries; symlink/special entry sizes included','allocated_bytes':'sum of st_blocks*512 by pathname; directory inode allocation excluded from payload byte metrics','hardlink_note':'Per-path allocated totals intentionally count every path. Per-root unique_inode_allocated_bytes deduplicates regular-file paths by (device,inode) within that scan root. APFS COW/snapshot sharing is not measured.','mtime':'nanosecond min/max include every lstat entry in the subtree','largest_files':'per-directory top 10 direct/recursive regular files; global top 100 in summary','protected':'Contents under .git/ai and other secret/control-named paths were not read; only filesystem metadata was recorded.','special_types':'FIFO, socket, character, block, and unknown nodes are lstat-only.'},'roots':roots,'global_largest_regular_files':global_top,'errors':errors,'complete':not errors,'manifest_bytes':manifest.stat().st_size,'directory_rows':sum(1 for _ in dirs.open(encoding='utf-8'))}
 (OUT/'coverage-summary.json').write_text(json.dumps(summary,indent=2,ensure_ascii=False)+'\n')
 print(json.dumps({'complete':summary['complete'],'roots':len(roots),'worktrees':len(selected),'errors':len(errors),'manifest_bytes':summary['manifest_bytes'],'directory_rows':summary['directory_rows'],'output':str(OUT)},indent=2))
if __name__=='__main__':main()
