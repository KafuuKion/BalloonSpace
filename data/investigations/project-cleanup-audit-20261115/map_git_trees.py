#!/usr/bin/env python3
"""Map orphan Git blob names from tree metadata; never read blob contents."""
from pathlib import Path
import collections,json,os,subprocess
p=Path(__file__).resolve().parent;root=p.parents[2]
objects={};trees=[]
for line in (p/'raw/objects.tsv').open():
    oid,kind,size,disk,base=line.split();objects[oid]=(kind,int(size),int(disk))
    if kind=='tree':trees.append(oid)
(p/'raw/all-trees.txt').write_text('\n'.join(trees)+'\n')
paths={};provenance={};reachable=set()
for name in ['reachable-paths.txt','reachable-no-replace.txt']:
    for line in (p/'raw'/name).open():
        oid,_,path=line.rstrip('\n').partition(' ');reachable.add(oid)
        if path and oid not in paths:paths[oid]=path;provenance[oid]='refs/reflogs'
tree_entries={};children=set()
with (p/'raw/all-trees.txt').open('rb') as inp:
    proc=subprocess.Popen(['/usr/bin/git','-C',str(root),'cat-file','--batch'],env=dict(os.environ,GIT_NO_REPLACE_OBJECTS='1',GIT_OPTIONAL_LOCKS='0'),stdin=inp,stdout=subprocess.PIPE,stderr=subprocess.PIPE)
    for expected in trees:
        header=proc.stdout.readline().decode().split();assert len(header)==3 and header[0]==expected and header[1]=='tree',header
        body=proc.stdout.read(int(header[2]));assert proc.stdout.read(1)==b'\n'
        entries=[];offset=0
        while offset<len(body):
            sp=body.index(b' ',offset);nul=body.index(b'\0',sp)
            mode=body[offset:sp];name=body[sp+1:nul].decode('utf-8',errors='replace');oid=body[nul+1:nul+21].hex();offset=nul+21
            entries.append((name,oid,mode==b'40000'))
            if mode==b'40000':children.add(oid)
        tree_entries[expected]=entries
    assert proc.wait()==0,proc.stderr.read().decode()
# Every unparented tree is a possible historical snapshot root. Refs/reflog
# paths take precedence; inferred orphan-tree paths retain their provenance.
visited=set()
for tree in [x for x in trees if x not in children]+trees:
    if tree in visited:continue
    stack=[(tree,'')]
    while stack:
        oid,prefix=stack.pop()
        if oid in visited:continue
        visited.add(oid)
        for name,child,is_tree in tree_entries.get(oid,[]):
            path=prefix+'/'+name if prefix else name
            if child not in paths:paths[child]=path;provenance[child]='tree-metadata-inferred'
            if is_tree:stack.append((child,path))
groups=collections.defaultdict(lambda:[0,0,0]);large=[];unmapped=[]
for oid,(kind,size,disk) in objects.items():
    if kind!='blob':continue
    path=paths.get(oid)
    if path:
        parts=path.split('/');group='/'.join(parts[:3]) if path.startswith('data/') else parts[0]
    else:group='(unmapped)'
    g=groups[group];g[0]+=1;g[1]+=size;g[2]+=disk
    if size>=1024*1024:large.append({'oid':oid,'path':path,'path_provenance':provenance.get(oid),'logical_bytes':size,'object_disk_bytes':disk,'reachable':oid in reachable})
    if not path:unmapped.append({'oid':oid,'logical_bytes':size,'object_disk_bytes':disk,'reachable':oid in reachable})
summary={'method':'all physical Git tree metadata parsed, without reading blob payloads; reference paths preferred; inferred orphan paths labelled',
 'tree_count':len(trees),'blob_groups':[{'path_group':k,'count':v[0],'logical_bytes':v[1],'object_disk_bytes':v[2]} for k,v in sorted(groups.items(),key=lambda x:-x[1][2])],
 'large_blobs':sorted(large,key=lambda x:-x['object_disk_bytes']),'unmapped_blobs':sorted(unmapped,key=lambda x:-x['object_disk_bytes']),
 'unmapped_count':len(unmapped),'unmapped_disk_bytes':sum(x['object_disk_bytes'] for x in unmapped)}
(p/'git-object-classification.json').write_text(json.dumps(summary,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({'tree_count':len(trees),'unmapped_count':len(unmapped),'unmapped_disk_bytes':summary['unmapped_disk_bytes'],'top_groups':summary['blob_groups'][:12]},ensure_ascii=False))
