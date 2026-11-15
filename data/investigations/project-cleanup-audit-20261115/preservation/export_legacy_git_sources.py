#!/usr/bin/env python3
"""Read two historical Git stores without touching their refs/index/objects."""
import collections, datetime, hashlib, json, os, pathlib, subprocess, sys
HERE=pathlib.Path(__file__).resolve().parent
OUT=HERE/'legacy-git'
STORES={
 'candidate':'~/Documents/Codex/2026-10-03/task/recovered-native/candidate/.git',
 'readback':'~/Documents/Codex/2026-10-03/task/recovered-native/bundle-readback.git'}
ENV=dict(os.environ,GIT_OPTIONAL_LOCKS='0',GIT_NO_REPLACE_OBJECTS='1')
SOURCE={'.swift','.c','.cc','.cpp','.h','.hpp','.m','.mm','.metal','.py','.sh','.bash','.js','.ts','.tsx','.rs','.go','.java','.kt','.sql','.patch','.diff','.pl','.rb','.html','.css','.glsl','.wgsl','.swiftfrag'}
CONFIG={'.json','.jsonl','.yaml','.yml','.toml','.plist','.xml','.ini','.cfg','.conf','.properties','.xcconfig','.entitlements','.svg','.balloonmesh','.md','.markdown','.txt','.csv','.tsv','.npz'}
EXCLUDED={'vendor','vendors','node_modules','__deprecated','target','deriveddata','sdk','sdks','modulecache','module-cache','build-cache','xcuserdata'}
MAX_CONFIG=2*1024*1024
MAX_CODE=8*1024*1024
DECISIONS_PATH=HERE/'legacy-review-decisions.json'
DECISIONS={(r['path'],r['oid']):r['decision'] for r in json.loads(DECISIONS_PATH.read_text())['decisions']} if DECISIONS_PATH.exists() else {}

def git(store,*args):
 return subprocess.check_output(['/usr/bin/git','--git-dir='+store,*args],env=ENV)
def classify(p,size):
 low=p.lower(); parts=low.split('/'); name=parts[-1]; ext=pathlib.PurePosixPath(name).suffix
 if any(x in EXCLUDED or x.startswith('.build') or x in ('.git','build','builds') for x in parts): return 'excluded_cache_vendor'
 if ext in {'.o','.a','.dylib','.so','.pcm','.swiftmodule','.zip','.xz','.gz','.tar','.png','.jpg','.jpeg','.gif','.mp4','.mov','.log','.profraw','.dat','.bin','.csv.gz'}: return 'excluded_output_binary'
 if ext in {'.csv','.tsv','.jsonl'} and any(w in low for w in ('trajectory','vertices','frame','capture','output','timing','metrics','result','trace','samples','logs/')):return 'excluded_large_result'
 if ext in SOURCE or name in {'.gitignore','.gitattributes','makefile','cmakelists.txt','dockerfile','package.swift','module.modulemap'} or any(name.endswith(x+suffix) for x in SOURCE for suffix in ('.bak','.orig','.before')):
  return 'selected' if size<=MAX_CODE else 'oversize_code_review'
 if ext in CONFIG or name in {'readme','license','notice','authors','manifest','module.modulemap'}:
  if ext in {'.json','.jsonl'} and size>65536 and any(w in low for w in ('trajectory','vertices','frames','result','capture','output','trace','samples','event')):return 'excluded_large_result'
  return 'selected' if size <= (16*1024*1024 if '/fixtures/' in low else MAX_CODE if ext == '.balloonmesh' else MAX_CONFIG) else 'oversize_config_review'
 return 'unknown_review'

def main():
 OUT.mkdir(parents=True,exist_ok=True)
 for folder in ('pool','commits','snapshots'): (OUT/folder).mkdir(exist_ok=True)
 sizes={}; objects={}; store_meta={}; started=datetime.datetime.now(datetime.timezone.utc).isoformat()
 for name,store in STORES.items():
  lines=git(store,'cat-file','--batch-all-objects','--batch-check=%(objectname) %(objecttype) %(objectsize)').decode().splitlines()
  objects[name]={}
  for line in lines:
   oid,typ,size=line.split();objects[name][oid]=typ;sizes[(name,oid)]=int(size)
  refs=git(store,'for-each-ref','--format=%(refname) %(objectname) %(objecttype)').decode().splitlines()
  shallow=pathlib.Path(store)/'shallow'
  store_meta[name]={'path':store,'refs':refs,'shallow':shallow.read_text().splitlines() if shallow.exists() else [],'physical_commits':sum(x=='commit' for x in objects[name].values())}
  print('inventoried',name,len(lines),'objects',store_meta[name]['physical_commits'],'commits',flush=True)
 pool_seen={}; tree_seen={}; records=[]; missing=[]; excluded=collections.Counter(); totals=collections.Counter()
 for name,store in STORES.items():
  cat=subprocess.Popen(['/usr/bin/git','--git-dir='+store,'cat-file','--batch'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,env=ENV)
  def body(oid):
   cat.stdin.write((oid+'\n').encode());cat.stdin.flush(); header=cat.stdout.readline().decode().strip().split()
   if len(header)!=3 or header[0]!=oid:raise RuntimeError('missing object '+oid+' '+str(header))
   size=int(header[2]); data=cat.stdout.read(size)
   if len(data)!=size or cat.stdout.read(1)!=b'\n':raise RuntimeError('short read '+oid)
   return data
  commits=sorted(k for k,v in objects[name].items() if v=='commit')
  for number,oid in enumerate(commits,1):
   raw=body(oid); (OUT/'commits'/oid).write_bytes(raw)
   fields=raw.split(b'\n\n',1)[0].splitlines(); tree=next(x[5:].decode() for x in fields if x.startswith(b'tree '));parents=[x[7:].decode() for x in fields if x.startswith(b'parent ')]
   author=next((x[7:].decode('utf-8','replace') for x in fields if x.startswith(b'author ')),'');committer=next((x[10:].decode('utf-8','replace') for x in fields if x.startswith(b'committer ')),'')
   snapshot=tree_seen.get((name,tree))
   if snapshot is None:
    listing=git(store,'ls-tree','-r','-z','--full-tree',tree); entries=[]
    for rec in listing.split(b'\0'):
     if not rec:continue
     info,p=rec.split(b'\t',1); mode,typ,blob=info.decode().split();path=p.decode('utf-8','surrogateescape')
     if typ!='blob': missing.append({'store':name,'tree':tree,'path':path,'reason':'non_blob_'+typ,'oid':blob});continue
     size=sizes.get((name,blob))
     if size is None:missing.append({'store':name,'tree':tree,'path':path,'reason':'missing_blob','oid':blob});continue
     decision=DECISIONS.get((path,blob))
     kind=('selected' if decision in ('preserve_body','unknown_preserve_body') else 'review_'+decision if decision else classify(path,size));excluded[kind]+=1
     if kind!='selected':
      if kind in ('unknown_review','oversize_code_review','oversize_config_review'):
       missing.append({'store':name,'tree':tree,'path':path,'reason':kind,'oid':blob,'size':size})
      continue
     if blob not in pool_seen:
      data=body(blob); sha=hashlib.sha256(data).hexdigest(); dest=OUT/'pool'/sha[:2]/sha
      dest.parent.mkdir(exist_ok=True)
      if dest.exists():
       if hashlib.sha256(dest.read_bytes()).hexdigest()!=sha:raise RuntimeError('pool conflict '+sha)
      else:dest.write_bytes(data)
      pool_seen[blob]=(sha,len(data));totals['unique_git_blobs']+=1;totals['logical_blob_bytes']+=len(data)
     sha,actual=pool_seen[blob];entries.append({'path':path,'mode':mode,'git_blob':blob,'sha256':sha,'bytes':actual});totals['snapshot_entries']+=1
    snapshot=tree; dest=OUT/'snapshots'/(tree+'.jsonl')
    encoded=''.join(json.dumps(x,ensure_ascii=True,separators=(',',':'))+'\n' for x in entries).encode()
    dest.write_bytes(encoded);tree_seen[(name,tree)]=tree
   records.append({'store':name,'commit':oid,'tree':tree,'parents':parents,'author':author,'committer':committer,'raw_commit':'commits/'+oid,'snapshot':'snapshots/'+snapshot+'.jsonl','shallow_boundary':oid in store_meta[name]['shallow']})
   if number%10==0 or number==len(commits):print(name,'commits',number,'/',len(commits),'selected_blobs',totals['unique_git_blobs'],'bytes',totals['logical_blob_bytes'],flush=True)
  cat.stdin.close(); cat.stdout.close()
  if cat.wait()!=0:raise RuntimeError('cat-file failed')
 (OUT/'commits.jsonl').write_text(''.join(json.dumps(x,ensure_ascii=True)+'\n' for x in records))
 with (OUT/'review-paths.jsonl').open('w') as f:
  for x in missing:f.write(json.dumps(x,ensure_ascii=True)+'\n')
 result={'started':started,'finished':datetime.datetime.now(datetime.timezone.utc).isoformat(),'source_stores':store_meta,'commits':len(records),'snapshots':len(set(x['tree'] for x in records)),'counts':dict(totals),'classification_entry_counts':dict(excluded),'review_paths_count':len(missing),'review_decisions':'../legacy-review-decisions.json','rules':{'source_extensions':sorted(SOURCE),'config_extensions':sorted(CONFIG),'max_config_bytes':MAX_CONFIG,'max_code_bytes':MAX_CODE,'exclude':'vendor, .build, SDK, build/cache, binary outputs and identified raw result arrays; all unknown/oversize paths in review-paths.jsonl'},'status':'complete'}
 (OUT/'manifest.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result['counts']),flush=True)
if __name__=='__main__':main()
