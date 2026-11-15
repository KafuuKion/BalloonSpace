#!/usr/bin/env python3
"""Preserve changed author inputs before activating the approved 1.5.17 source."""
import base64,datetime,hashlib,json,os,pathlib,shutil,subprocess,tarfile,tempfile
out=pathlib.Path(__file__).resolve().parent;root=out.parents[3]
env=dict(os.environ,GIT_OPTIONAL_LOCKS='0')
scopes=['Sources','Tests','Resources','balloon-assets','packaging','scripts','Package.swift','Package.resolved']
def git(*args):return subprocess.check_output(['/usr/bin/git','-C',str(root),*args],env=env)
def xattrs(path):
    names=subprocess.check_output(['/usr/bin/xattr','-s',str(path)],text=True).splitlines()
    return {a:''.join(subprocess.check_output(['/usr/bin/xattr','-s','-px',a,str(path)],text=True).split()) for a in names}
changed=set(x.decode() for x in git('diff','--name-only','-z','HEAD','--',*scopes).split(b'\0') if x)
changed.update(x.decode() for x in git('ls-files','--others','--exclude-standard','-z','--',*scopes).split(b'\0') if x)
manifest=[]
for name in sorted(changed):
    p=root/name
    if not p.exists() and not p.is_symlink():manifest.append({'path':name,'state':'deleted'});continue
    s=p.lstat();row={'path':name,'bytes':s.st_size,'mode':s.st_mode,'uid':s.st_uid,'gid':s.st_gid,'mtime_ns':s.st_mtime_ns,'flags':getattr(s,'st_flags',0)}
    if p.is_symlink():row['symlink']=os.readlink(p)
    else:row['sha256']=hashlib.sha256(p.read_bytes()).hexdigest()
    row['xattrs_hex']=xattrs(p)
    manifest.append(row)
archive=out/'pre-promotion-author-inputs.tar.xz'
assert not archive.exists()
with tempfile.TemporaryDirectory(prefix='balloon-pre-promotion-') as td:
    td=pathlib.Path(td);tarpath=td/'author-inputs.tar'
    with tarfile.open(tarpath,'w',format=tarfile.PAX_FORMAT) as t:
        for row in manifest:
            if row.get('state')=='deleted':continue
            t.add(root/row['path'],arcname=row['path'],recursive=False)
    with archive.open('xb') as f:subprocess.run(['xz','-9','-T1','-c',str(tarpath)],stdout=f,check=True)
    subprocess.run(['xz','-t',str(archive)],check=True)
    restore=td/'restore';restore.mkdir()
    with tarfile.open(archive,'r:xz') as t:t.extractall(restore,filter='data')
    for row in manifest:
        if row.get('state')=='deleted':continue
        restored=restore/row['path'];original=root/row['path']
        if 'symlink' in row:assert os.readlink(restored)==row['symlink'];continue
        assert hashlib.sha256(restored.read_bytes()).hexdigest()==row['sha256'],row['path']
        assert hashlib.sha256(original.read_bytes()).hexdigest()==row['sha256'],row['path']
        # Restore and compare the metadata recorded outside tar's portability
        # representation. No original file's metadata is changed.
        os.chmod(restored,row['mode'] & 0o7777);os.chown(restored,row['uid'],row['gid'])
        os.utime(restored,ns=(row['mtime_ns'],row['mtime_ns']))
        for a,v in row['xattrs_hex'].items():subprocess.run(['/usr/bin/xattr','-s','-wx',a,v,str(restored)],check=True)
        actual=restored.lstat();assert (actual.st_mode & 0o7777)==(row['mode'] & 0o7777)
        assert actual.st_mtime_ns==row['mtime_ns']
report={'created_at':datetime.datetime.now(datetime.timezone.utc).isoformat(),'baseline_head':git('rev-parse','HEAD').decode().strip(),
 'purpose':'Current main author input delta preserved before making 1.5.17 the active source. Full tracked diff is retained separately.',
 'archive':archive.name,'archive_bytes':archive.stat().st_size,'archive_sha256':hashlib.sha256(archive.read_bytes()).hexdigest(),
 'restore_verified':True,'records':manifest}
(out/'pre-promotion-author-inputs.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
print(json.dumps({'files':len(manifest),'archive_bytes':archive.stat().st_size,'restore_verified':True}))
