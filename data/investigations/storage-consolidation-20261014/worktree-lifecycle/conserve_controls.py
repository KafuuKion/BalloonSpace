#!/usr/bin/env python3
"""Conserve exact cleared project Git administrative controls, never global config."""
import datetime, hashlib, io, json, lzma, os, stat, tarfile
from pathlib import Path

ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle'
ARC=ROOT/'data/archives/worktree-conservation-20261014'
ALLOWED={'AUTO_MERGE','CLAUDE_BASE','COMMIT_EDITMSG','HEAD','ORIG_HEAD','commondir','gitdir','index',
         'logs/HEAD','info/sparse-checkout','codex-thread.json','codex-synced-branch.json','config.worktree'}

def sha(b):return hashlib.sha256(b).hexdigest()
def pin(s):return (s.st_dev,s.st_ino,s.st_size,s.st_mode,s.st_uid,s.st_gid,s.st_mtime_ns,s.st_ctime_ns,s.st_flags)

def main():
    screen=json.loads((OUT/'admin-metadata-screen.json').read_text())
    maps=json.loads((OUT/'file-mapping/summary.json').read_text())
    identities={w['path']:w for w in maps['worktrees']}
    target=ARC/'git-controls.tar.xz'
    if target.exists():raise RuntimeError('Frozen controls archive already exists.')
    members=[];controllers=[]
    with target.open('xb') as raw, lzma.LZMAFile(raw,'w',format=lzma.FORMAT_XZ,preset=9) as compressed, tarfile.open(fileobj=compressed,mode='w|',format=tarfile.PAX_FORMAT) as tar:
        for tree in screen['worktrees']:
            identity=identities[tree['worktree']]['identity'];files=list(tree['files'])
            files.append({'path':str(Path(tree['worktree'])/'.git'),'relative_admin_path':'original-dot-git'})
            managed=False
            for row in files:
                rel=row['relative_admin_path'];path=Path(row['path'])
                if rel not in ALLOWED|{'original-dot-git'}:raise RuntimeError('Unclassified project admin control: '+rel)
                before=path.lstat()
                if not stat.S_ISREG(before.st_mode):raise RuntimeError('Nonregular Git control: '+str(path))
                fd=os.open(path,os.O_RDONLY|os.O_NOFOLLOW)
                try:
                    if pin(os.fstat(fd))!=pin(before):raise RuntimeError('Control changed at open.')
                    data=b''
                    while True:
                        chunk=os.read(fd,1024*1024)
                        if not chunk:break
                        data+=chunk
                    if pin(os.fstat(fd))!=pin(before) or pin(path.lstat())!=pin(before):raise RuntimeError('Control changed during capture.')
                finally:os.close(fd)
                digest=sha(data)
                if rel=='index' and digest!=identities[tree['worktree']]['raw_index_file']['sha256']:
                    raise RuntimeError('Index differs from pinned file map.')
                if rel=='original-dot-git' and not data.startswith(b'gitdir: '):raise RuntimeError('Unexpected worktree sentinel.')
                if rel=='codex-thread.json':
                    obj=json.loads(data);managed=True
                    controllers.append({'identity':identity,'worktree':tree['worktree'],'admin_id':tree['admin_id'],
                        'controller_keys':sorted(obj),'thread_id':obj.get('threadId',obj.get('thread_id')),
                        'project_control_sha256':digest,'owner_supported_lifecycle_required':True})
                name=identity+'/admin/'+rel
                info=tarfile.TarInfo(name);info.size=len(data);info.mode=stat.S_IMODE(before.st_mode)
                info.uid=before.st_uid;info.gid=before.st_gid;info.mtime=before.st_mtime
                info.pax_headers={'mtime':str(before.st_mtime_ns/1e9)}
                tar.addfile(info,io.BytesIO(data))
                members.append({'name':name,'bytes':len(data),'sha256':digest,'source_path':str(path),
                    'mode':stat.S_IMODE(before.st_mode),'uid':before.st_uid,'gid':before.st_gid,'mtime_ns':before.st_mtime_ns,
                    'source_inode':before.st_ino,'source_device':before.st_dev,'source_stable':True})
    manifest=ARC/'git-controls-members.json'
    manifest.write_text(json.dumps({'schema':1,'members':members},indent=2)+'\n')
    receipt={'schema':1,'completed_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),
        'archive':str(target.relative_to(ROOT)),'archive_bytes':target.stat().st_size,
        'archive_sha256':sha(target.read_bytes()),'members':len(members),'uncompressed_bytes':sum(x['bytes'] for x in members),
        'member_manifest':str(manifest.relative_to(ROOT)),'member_manifest_sha256':sha(manifest.read_bytes()),
        'source_git_controls_unchanged':True,'global_config_or_config_pointer_target_read':False,
        'restore_test_pending':True,'codex_managed_count':len(controllers)}
    (OUT/'git-controls-archive.json').write_text(json.dumps(receipt,indent=2)+'\n')
    (OUT/'codex-controller-ownership.json').write_text(json.dumps({'schema':1,'controllers':controllers,'values_not_emitted':True},indent=2)+'\n')
    plan=json.loads((OUT/'lifecycle-plan.json').read_text())
    paths={x['worktree'] for x in controllers}
    for w in plan['worktrees']:
        if w['path'] in paths:w['owner']='Codex-managed project controller; supported owner lifecycle review required';w['codex_managed']=True
        elif not w.get('main'):w['codex_managed']=False
    plan['codex_managed_non_main_count']=len(paths)
    (OUT/'lifecycle-plan.json').write_text(json.dumps(plan,indent=2)+'\n')
    print(json.dumps(receipt))
if __name__=='__main__':main()
