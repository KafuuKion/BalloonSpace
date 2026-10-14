#!/usr/bin/env python3
"""Extract each conserved Git control into a new isolated file and verify its bytes."""
import datetime,hashlib,json,os,tarfile
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle'
ARC=ROOT/'data/archives/worktree-conservation-20261014'
def main():
    dest=ARC/'restored-controls'
    if dest.exists():raise RuntimeError('Existing restoration is frozen; do not overwrite.')
    manifest=json.loads((ARC/'git-controls-members.json').read_text());expected={x['name']:x for x in manifest['members']}
    source=ARC/'git-controls.tar.xz';receipt=json.loads((OUT/'git-controls-archive.json').read_text())
    if hashlib.sha256(source.read_bytes()).hexdigest()!=receipt['archive_sha256']:raise RuntimeError('Archive identity mismatch.')
    dest.mkdir();actual=[]
    with tarfile.open(source,'r|xz') as tar:
        for m in tar:
            if not m.isfile() or m.name not in expected or any(x in ('','.','..') for x in m.name.split('/')):raise RuntimeError('Unexpected control member.')
            p=dest/m.name;p.parent.mkdir(parents=True,exist_ok=True)
            h=hashlib.sha256();size=0
            with tar.extractfile(m) as src,p.open('xb') as f:
                while True:
                    d=src.read(1024*1024)
                    if not d:break
                    f.write(d);h.update(d);size+=len(d)
            e=expected[m.name]
            if size!=e['bytes'] or h.hexdigest()!=e['sha256']:raise RuntimeError('Restored control bytes differ.')
            os.chmod(p,e['mode']);os.utime(p,ns=(e['mtime_ns'],e['mtime_ns']))
            s=p.stat()
            if s.st_ino==e['source_inode'] and s.st_dev==e['source_device']:raise RuntimeError('Restored control aliases original inode.')
            actual.append({'member':m.name,'bytes':size,'sha256':h.hexdigest(),'mode':s.st_mode&0o7777,'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'distinct_source_inode':True})
    if sorted(x['member'] for x in actual)!=sorted(expected):raise RuntimeError('Member set mismatch.')
    result={'schema':1,'completed_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'pass_bytes_and_basic_metadata':True,
        'restored_exclusively_from_archive':True,'archive_sha256':receipt['archive_sha256'],'members':len(actual),
        'restored_logical_bytes':sum(x['bytes'] for x in actual),'full_acl_xattr_birthtime_verification_pending':True,'actual_members':actual}
    (OUT/'git-controls-extraction-proof.json').write_text(json.dumps(result,indent=2)+'\n')
    print(json.dumps({k:v for k,v in result.items() if k!='actual_members'}))
if __name__=='__main__':main()
