#!/usr/bin/env python3
"""Seal recovery metadata and actually restore every archive member to a new namespace."""
import datetime,gzip,hashlib,json,lzma,os,tarfile
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle'
ARC=ROOT/'data/archives/worktree-conservation-20261014'
def sha(p):
    h=hashlib.sha256()
    with p.open('rb') as f:
        for b in iter(lambda:f.read(1024*1024),b''):h.update(b)
    return h.hexdigest()
def guard(extra=0):
    s=os.statvfs(ROOT)
    if s.f_bavail*s.f_frsize<10*1024**3+256*1024**2+extra:raise RuntimeError('Metadata recovery free-space reserve reached.')
def main():
    archive=ARC/'worktree-metadata.tar.xz';dest=ARC/'restored-metadata'
    if archive.exists() or dest.exists():raise RuntimeError('Frozen metadata archive/restore already exists.')
    files=[]
    for sub in ['file-mapping/source-hashes','file-mapping/source-metadata']:
        for p in sorted((OUT/sub).iterdir()):
            if p.is_file() and p.suffix in ('.json','.gz','.py','.sha256'):files.append(p)
    for name in ['file-mapping/summary.json','file-mapping/clearance-summary.json','file-mapping/cleared-rows.jsonl.gz',
        'recovery-content-plan.jsonl.gz','recovery-content-plan-summary.json','history-summary.json','lifecycle-plan.json',
        'conservation-refs-created.json','bundle-generation.json','bundle-isolated-proof.json','codex-controller-ownership.json',
        'codex-owner-status.json','protected-diagnostic-clearance.json','protected-history-review.json','git-controls-archive.json']:
        p=OUT/name
        if p.exists():files.append(p)
    total=sum(p.stat().st_size for p in files);guard(total*2+32*1024**2)
    members=[]
    with archive.open('xb') as raw,lzma.LZMAFile(raw,'w',format=lzma.FORMAT_XZ,preset=9) as compressed,tarfile.open(fileobj=compressed,mode='w|',format=tarfile.PAX_FORMAT) as tar:
        for p in files:
            guard();before=p.stat();name=str(p.relative_to(OUT));digest=sha(p)
            info=tarfile.TarInfo(name);info.size=before.st_size;info.mode=0o644;info.uid=os.getuid();info.gid=os.getgid();info.mtime=0
            with p.open('rb') as f:tar.addfile(info,f)
            if p.stat().st_mtime_ns!=before.st_mtime_ns or sha(p)!=digest:raise RuntimeError('Metadata changed while sealing.')
            members.append({'name':name,'bytes':before.st_size,'sha256':digest})
    manifest=ARC/'worktree-metadata-members.json';manifest.write_text(json.dumps({'schema':1,'members':members},indent=2)+'\n')
    expected={x['name']:x for x in members};dest.mkdir();seen=[]
    with tarfile.open(archive,'r|xz') as tar:
        for m in tar:
            guard()
            if not m.isfile() or m.name not in expected or any(x in ('','.','..') for x in m.name.split('/')):raise RuntimeError('Unexpected metadata member.')
            p=dest/m.name;p.parent.mkdir(parents=True,exist_ok=True);h=hashlib.sha256();n=0
            with tar.extractfile(m) as src,p.open('xb') as f:
                for b in iter(lambda:src.read(1024*1024),b''):f.write(b);h.update(b);n+=len(b)
            if n!=expected[m.name]['bytes'] or h.hexdigest()!=expected[m.name]['sha256']:raise RuntimeError('Restored metadata body mismatch.')
            seen.append(m.name)
    if sorted(seen)!=sorted(expected):raise RuntimeError('Metadata member set mismatch.')
    result={'schema':1,'completed_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'pass':True,
        'archive_path':str(archive.relative_to(ROOT)),'archive_sha256':sha(archive),'archive_bytes':archive.stat().st_size,
        'member_manifest':str(manifest.relative_to(ROOT)),'member_manifest_sha256':sha(manifest),'member_count':len(members),
        'restored_logical_bytes':total,'full_member_hash_and_set_equal':True,'real_restoration':True,'source_payloads_excluded':True}
    (OUT/'metadata-archive-restoration-proof.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result),flush=True)
if __name__=='__main__':main()
