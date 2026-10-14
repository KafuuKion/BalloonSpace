#!/usr/bin/env python3
"""No-follow lstat census for the final hot-storage audit. Read-only on inputs."""
from pathlib import Path
import os, stat, json, time, hashlib

BASE=Path('~/Documents/Dev/BalloonSpace')
OUT=BASE/'data/investigations/storage-consolidation-20261014/report/final-hot-storage-audit'
DATA=BASE/'data'
PROTECTED={
 'data/worktrees/v2-n3-product-bridge-2026-09-26',
}
MIB=1024**2
GIB=1024**3
FILE_LIMIT=20*MIB
TREE_LIMIT=100*MIB
ARCHIVE_SUFFIXES=('.tar.xz','.tar.gz','.tgz','.zip','.7z','.tar.zst','.tar')

def rel(p): return str(p.relative_to(BASE))

def main():
    OUT.mkdir(parents=True,exist_ok=True)
    started=time.time()
    rows=[]; dirs={'data':0}; races=[]; skipped=[]
    def walk(start):
        stack=[start]
        while stack:
            directory=stack.pop()
            try: entries=list(os.scandir(directory))
            except FileNotFoundError:
                races.append({'path':rel(directory),'event':'directory-disappeared-before-scan'});continue
            except PermissionError as e:
                races.append({'path':rel(directory),'event':'directory-not-readable','error':str(e)});continue
            for e in entries:
                p=Path(e.path); rp=rel(p)
                if any(rp==x or rp.startswith(x+'/') for x in PROTECTED):
                    if rp in PROTECTED: skipped.append({'path':rp,'reason':'protected registered worktree excluded by task'})
                    continue
                try: s=e.stat(follow_symlinks=False)
                except FileNotFoundError:
                    races.append({'path':rp,'event':'entry-disappeared-during-scan'});continue
                mode=s.st_mode
                if stat.S_ISDIR(mode):
                    row={'path':rp,'kind':'directory','size':s.st_size,'mode':stat.S_IMODE(mode),'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'dev':s.st_dev,'inode':s.st_ino,'flags':getattr(s,'st_flags',None)}
                    rows.append(row);dirs[rp]=0;stack.append(p)
                elif stat.S_ISREG(mode):
                    row={'path':rp,'kind':'regular','size':s.st_size,'mode':stat.S_IMODE(mode),'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'dev':s.st_dev,'inode':s.st_ino,'flags':getattr(s,'st_flags',None)}
                    rows.append(row)
                    parent=p.parent
                    while parent!=BASE and (parent==DATA or DATA in parent.parents):
                        dirs[rel(parent)]=dirs.get(rel(parent),0)+s.st_size
                        parent=parent.parent
                elif stat.S_ISLNK(mode):
                    try: target=os.readlink(p)
                    except OSError as ex: target=f'<readlink-error:{ex}>'
                    rows.append({'path':rp,'kind':'symlink','size':s.st_size,'mode':stat.S_IMODE(mode),'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'dev':s.st_dev,'inode':s.st_ino,'flags':getattr(s,'st_flags',None),'target':target})
                elif stat.S_ISFIFO(mode): rows.append({'path':rp,'kind':'fifo','size':s.st_size,'mode':stat.S_IMODE(mode),'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'dev':s.st_dev,'inode':s.st_ino,'flags':getattr(s,'st_flags',None)})
                elif stat.S_ISSOCK(mode): rows.append({'path':rp,'kind':'socket','size':s.st_size,'mode':stat.S_IMODE(mode),'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'dev':s.st_dev,'inode':s.st_ino,'flags':getattr(s,'st_flags',None)})
                else: rows.append({'path':rp,'kind':'special','size':s.st_size,'mode':stat.S_IMODE(mode),'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'dev':s.st_dev,'inode':s.st_ino,'flags':getattr(s,'st_flags',None)})
    walk(DATA)
    # Include only regular files directly at the project root; never recurse into other domains here.
    root_direct=[]
    for e in os.scandir(BASE):
        p=Path(e.path)
        if p.name=='.git': continue
        try:s=e.stat(follow_symlinks=False)
        except FileNotFoundError:
            races.append({'path':p.name,'event':'root-entry-disappeared-during-scan'});continue
        if stat.S_ISREG(s.st_mode):
            r={'path':p.name,'kind':'regular','size':s.st_size,'mode':stat.S_IMODE(s.st_mode),'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'dev':s.st_dev,'inode':s.st_ino,'flags':getattr(s,'st_flags',None)}
            root_direct.append(r)
    rows.sort(key=lambda r:r['path'])
    large_files=[r for r in rows if r['kind']=='regular' and r['size']>FILE_LIMIT]
    root_large=[r for r in root_direct if r['size']>FILE_LIMIT]
    large_trees=[{'path':p,'logical_bytes':n} for p,n in dirs.items() if n>TREE_LIMIT and p!='data/archives' and not p.startswith('data/archives/')]
    # Avoid representing a single large tree as hundreds of nested duplicate totals; retain maximal paths.
    large_tree_paths={x['path'] for x in large_trees}
    maximal=[]
    for x in large_trees:
        parts=Path(x['path']).parts
        if not any('/'.join(parts[:i]) in large_tree_paths for i in range(2,len(parts))): maximal.append(x)
    def is_archive(p): return p.lower().endswith(ARCHIVE_SUFFIXES)
    archive_carriers=[r for r in large_files if is_archive(r['path'])]
    nonarchive_large_files=[r for r in large_files if not is_archive(r['path'])]
    census=OUT/'filesystem-census.jsonl'
    with census.open('w') as f:
        for r in rows:f.write(json.dumps(r,separators=(',',':'))+'\n')
    rootfile=OUT/'root-direct-large-files.json'
    rootfile.write_text(json.dumps(root_large,indent=2)+'\n')
    largefile=OUT/'large-files-over-20MiB.json'
    largefile.write_text(json.dumps(large_files,indent=2)+'\n')
    subfile=OUT/'nonarchive-subtrees-over-100MiB.json'
    subfile.write_text(json.dumps(sorted(maximal,key=lambda x:-x['logical_bytes']),indent=2)+'\n')
    archfile=OUT/'large-archive-carriers-over-20MiB.json'
    archfile.write_text(json.dumps(archive_carriers,indent=2)+'\n')
    result={'schema':1,'scan_started_epoch':started,'scan_completed_epoch':time.time(),'scope':'No-follow lstat of all entries under current project data plus regular files directly at project root. Does not traverse project .git, active GitAI producer bodies, external paths, or protected registered worktrees; one in-project registered worktree excluded by exact lifecycle path. No file contents or large archive bytes read/hash during census.','excluded_protected_worktrees':skipped,'races':races,'data_entry_count':len(rows),'data_regular_file_count':sum(r['kind']=='regular' for r in rows),'data_directory_count':sum(r['kind']=='directory' for r in rows),'data_symlink_count':sum(r['kind']=='symlink' for r in rows),'data_logical_regular_bytes':sum(r['size'] for r in rows if r['kind']=='regular'),'root_direct_regular_count':len(root_direct),'root_direct_large_file_count':len(root_large),'large_file_threshold_bytes':FILE_LIMIT,'large_file_count':len(large_files),'large_file_logical_bytes':sum(r['size'] for r in large_files),'nonarchive_large_file_count':len(nonarchive_large_files),'archive_carrier_count':len(archive_carriers),'archive_carrier_logical_bytes':sum(r['size'] for r in archive_carriers),'nonarchive_subtree_threshold_bytes':TREE_LIMIT,'large_directory_count_all':len(large_trees),'maximal_nonarchive_subtree_count':len(maximal),'largest_subtrees':sorted(maximal,key=lambda x:-x['logical_bytes'])[:40],'filesystem_census_jsonl':str(census.relative_to(BASE)),'filesystem_census_sha256':hashlib.sha256(census.read_bytes()).hexdigest(),'large_files_report':str(largefile.relative_to(BASE)),'root_direct_report':str(rootfile.relative_to(BASE)),'subtrees_report':str(subfile.relative_to(BASE)),'archive_carriers_report':str(archfile.relative_to(BASE))}
    (OUT/'filesystem-summary.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps({k:v for k,v in result.items() if k not in {'largest_subtrees','excluded_protected_worktrees','races'}},indent=2))
    print('largest_subtrees='+json.dumps(result['largest_subtrees'][:15]))
    print('scan_races='+json.dumps(races))
if __name__=='__main__': main()
