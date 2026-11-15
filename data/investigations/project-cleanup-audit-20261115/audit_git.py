#!/usr/bin/env python3
"""Inventory Git objects and references without changing the repository."""
import collections, datetime, json, os, pathlib, subprocess, time
out=pathlib.Path(__file__).resolve().parent
root=out.parents[2]
raw=out/'raw';raw.mkdir(exist_ok=True)
env=dict(os.environ,GIT_OPTIONAL_LOCKS='0',GIT_TERMINAL_PROMPT='0')
def git(name,args):
    start=time.monotonic()
    with (raw/name).open('wb') as f:
        p=subprocess.run(['/usr/bin/git','-C',str(root),*args],env=env,stdout=f,stderr=subprocess.PIPE)
    if p.returncode:raise RuntimeError((args,p.returncode,p.stderr.decode()))
    return {'command':args,'seconds':round(time.monotonic()-start,3),'bytes':(raw/name).stat().st_size}
started=datetime.datetime.now(datetime.timezone.utc).isoformat();runs=[]
runs.append(git('refs.tsv',['for-each-ref','--format=%(refname)\t%(objectname)\t%(objecttype)\t%(creatordate:iso8601)\t%(subject)']))
runs.append(git('reachable-paths.txt',['rev-list','--objects','--all','--reflog']))
runs.append(git('objects.tsv',['cat-file','--batch-all-objects','--unordered','--batch-check=%(objectname) %(objecttype) %(objectsize) %(objectsize:disk) %(deltabase)']))
runs.append(git('worktrees.txt',['worktree','list','--porcelain']))
runs.append(git('tracked-status.txt',['status','--porcelain=v1','--untracked-files=all']))
paths={}
for line in (raw/'reachable-paths.txt').open():
    oid,_,path=line.rstrip('\n').partition(' ')
    paths.setdefault(oid,path)
totals=collections.defaultdict(lambda:{'count':0,'logical_bytes':0,'object_disk_bytes':0});blobs=[];unreachable=[]
for line in (raw/'objects.tsv').open():
    oid,kind,size,disk,base=line.split();size=int(size);disk=int(disk)
    t=totals[kind];t['count']+=1;t['logical_bytes']+=size;t['object_disk_bytes']+=disk
    row={'oid':oid,'type':kind,'logical_bytes':size,'object_disk_bytes':disk,'delta_base':base,'path':paths.get(oid),'reachable_from_refs_or_reflogs':oid in paths}
    if kind=='blob' and size>=1024*1024:blobs.append(row)
    if oid not in paths:unreachable.append(row)
refs=[];ns=collections.Counter()
for line in (raw/'refs.tsv').open():
    parts=line.rstrip('\n').split('\t',4);refs.append(dict(zip(['ref','oid','type','date','subject'],parts)));ns['/'.join(parts[0].split('/')[:2])]+=1
report={'started_at':started,'finished_at':datetime.datetime.now(datetime.timezone.utc).isoformat(),'root':str(root),'commands':runs,
        'object_totals':dict(totals),'ref_count':len(refs),'ref_namespaces':dict(ns),'refs':refs,
        'large_blobs':sorted(blobs,key=lambda x:-x['object_disk_bytes']),
        'unreachable_object_totals':{'count':len(unreachable),'logical_bytes':sum(x['logical_bytes'] for x in unreachable),'object_disk_bytes':sum(x['object_disk_bytes'] for x in unreachable)},
        'large_unreachable':sorted(unreachable,key=lambda x:-x['object_disk_bytes'])[:100],
        'notes':'object_disk_bytes is Git object representation size, not APFS physical reclamation; rev-list includes reflogs; unreachable is a candidate fact, not deletion authority.'}
(out/'git-audit.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({k:v for k,v in report.items() if k in ['object_totals','ref_count','ref_namespaces','unreachable_object_totals','commands']},ensure_ascii=False))
