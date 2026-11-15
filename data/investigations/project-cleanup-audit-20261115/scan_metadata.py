#!/usr/bin/env python3
"""Read-only lstat inventory. Does not follow links or read file contents."""
import argparse, collections, datetime, json, os, pathlib, stat, time

parser=argparse.ArgumentParser()
parser.add_argument('--root',action='append',default=[])
parser.add_argument('--roots-json')
parser.add_argument('--stem',required=True)
args=parser.parse_args()
out=pathlib.Path(__file__).resolve().parent
roots=args.root+(json.loads(pathlib.Path(args.roots_json).read_text()) if args.roots_json else [])
roots=sorted(set(os.path.abspath(x) for x in roots),key=lambda x:(len(pathlib.Path(x).parts),x))
selected=[]
for root in roots:
    if not any(root==x or root.startswith(x+os.sep) for x in selected):selected.append(root)
started=datetime.datetime.now(datetime.timezone.utc).isoformat()
errors=[];summaries=[];seen=set();all_unique=0;count=0
with (out/(args.stem+'.ndjson')).open('w') as stream:
    for root in selected:
        begin=time.monotonic();groups={};big=[];symlinks=[];git_markers=[];files=dirs=links=logical=allocated=unique=0
        stack=[root]
        while stack:
            path=stack.pop()
            if path==str(out):continue # only this audit's newly generated output
            try:s=os.lstat(path)
            except OSError as e:errors.append({'path':path,'operation':'lstat','error':str(e)});continue
            kind='directory' if stat.S_ISDIR(s.st_mode) else 'symlink' if stat.S_ISLNK(s.st_mode) else 'file' if stat.S_ISREG(s.st_mode) else 'other'
            rel=os.path.relpath(path,root)
            row={'root':root,'path':rel,'kind':kind,'logical_bytes':s.st_size,'allocated_bytes':s.st_blocks*512,'mtime_ns':s.st_mtime_ns,'device':s.st_dev,'inode':s.st_ino,'nlink':s.st_nlink,'mode':s.st_mode}
            if kind=='symlink':
                try:row['target']=os.readlink(path)
                except OSError as e:errors.append({'path':path,'operation':'readlink','error':str(e)})
                symlinks.append({'path':rel,'target':row.get('target')});links+=1
            if os.path.basename(path)=='.git':git_markers.append({'path':rel,'kind':kind})
            stream.write(json.dumps(row,ensure_ascii=False,separators=(',',':'))+'\n');count+=1
            if kind=='directory':
                dirs+=1
                try:
                    with os.scandir(path) as it:stack.extend(entry.path for entry in it)
                except OSError as e:errors.append({'path':path,'operation':'scandir','error':str(e)})
                continue
            files+=kind=='file';logical+=s.st_size;allocated+=s.st_blocks*512
            key=(s.st_dev,s.st_ino)
            if key not in seen:unique+=s.st_blocks*512;all_unique+=s.st_blocks*512;seen.add(key)
            parts=pathlib.Path(rel).parts
            for n in range(1,min(len(parts),4)+1):
                name='/'.join(parts[:n]);g=groups.setdefault(name,[0,0,0]);g[0]+=s.st_size;g[1]+=s.st_blocks*512;g[2]+=1
            if s.st_size>=16*1024*1024:big.append({'path':rel,'logical_bytes':s.st_size,'allocated_bytes':s.st_blocks*512,'mtime_ns':s.st_mtime_ns})
        summaries.append({'root':root,'files':files,'directories':dirs,'symlinks':links,'logical_bytes':logical,'allocated_path_bytes':allocated,'allocated_new_inode_bytes':unique,
                          'elapsed_seconds':round(time.monotonic()-begin,3),'groups':[{'path':k,'logical_bytes':v[0],'allocated_bytes':v[1],'entries':v[2]} for k,v in sorted(groups.items(),key=lambda x:-x[1][1])],
                          'large_files':sorted(big,key=lambda x:-x['allocated_bytes']),'git_markers':git_markers,'links':symlinks})
        print(json.dumps({'root':root,'files':files,'allocated_path_bytes':allocated,'errors_so_far':len(errors)},ensure_ascii=False),flush=True)
report={'started_at':started,'finished_at':datetime.datetime.now(datetime.timezone.utc).isoformat(),'method':'lstat; no symlink traversal; no file hashing; file allocation excludes directory metadata; hardlinks deduplicated across roots',
        'excluded_audit_output':str(out),'input_roots':roots,'selected_roots':selected,'entries':count,'allocated_unique_inode_bytes':all_unique,'errors':errors,'complete':not errors,'roots':summaries}
(out/(args.stem+'.json')).write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
