#!/usr/bin/env python3
"""Dry-run by default. Restore recorded group0 ownership ONLY on exact recovery copies.
Never follows symlinks or operates on original worktrees; no recursive chown command.
"""
import argparse,datetime,gzip,hashlib,json,os,stat
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
ALLOWED=[ROOT/'data/archives/worktree-conservation-20261014/privileged-recovery-20261015/recovery-worktrees',ROOT/'data/archives/worktree-conservation-20261014/recovery-worktrees',
         ROOT/'__deprecated/storage-consolidation-20261014/worktree-recovery-tests/recovery-worktrees']
def digest(p):return hashlib.sha256(p.read_bytes()).hexdigest()
def main():
    p=argparse.ArgumentParser();p.add_argument('--plan',type=Path,required=True);p.add_argument('--plan-sha256',required=True);p.add_argument('--apply',action='store_true');a=p.parse_args()
    if digest(a.plan)!=a.plan_sha256:raise RuntimeError('Ownership plan SHA mismatch.')
    plan=json.loads(a.plan.read_text());image_root=Path(plan['recovery_root'])
    if image_root not in ALLOWED or image_root.is_symlink():raise RuntimeError('Only exact task-owned recovery namespaces are allowed.')
    if a.apply and os.geteuid()!=0:raise RuntimeError('Apply requires the user to invoke this exact reviewed command with sudo.')
    count=0;changed=0;items=[]
    for tree in plan['trees']:
        identity=tree['identity']
        if identity.split('-')[0] not in {'07','08','09','10','11','12'}:raise RuntimeError('Only six recorded historical ownership-exception trees are allowed.')
        md=Path(tree['metadata_file'])
        if digest(md)!=tree['metadata_sha256']:raise RuntimeError('Frozen metadata map SHA mismatch.')
        image=image_root/identity
        if not image.is_dir() or image.is_symlink():raise RuntimeError('Exact restored image root is unavailable; regenerate the recovery copy first.')
        with gzip.open(md,'rt') as f:
            for line in f:
                row=json.loads(line)
                if row['type']=='absent_source_path':continue
                m=row['current_lstat_after']
                if m['gid']!=0:continue
                if m['uid']!=504:raise RuntimeError('Unexpected recorded historical owner.')
                rel=row['path'];parts=[] if rel=='.' else rel.split('/')
                if any(v in ('','.','..') for v in parts):raise RuntimeError('Unsafe metadata relative path.')
                rootfd=os.open(image,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW);fd=None
                try:
                    for component in parts[:-1]:
                        nxt=os.open(component,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW,dir_fd=rootfd);os.close(rootfd);rootfd=nxt
                    if not parts:fd=os.dup(rootfd)
                    else:
                        flags=os.O_RDONLY|getattr(os,'O_SYMLINK',0x200000) if row['type']=='symlink' else os.O_RDONLY|os.O_NOFOLLOW|(os.O_DIRECTORY if row['type']=='directory' else 0)
                        fd=os.open(parts[-1],flags,dir_fd=rootfd)
                    s=os.fstat(fd)
                    if s.st_uid!=504 or s.st_gid not in (20,0):raise RuntimeError('Unexpected current recovery-copy ownership.')
                    if stat.S_IFMT(s.st_mode)!=stat.S_IFMT(m['mode_with_type']):raise RuntimeError('Recovery-copy type differs.')
                    count+=1
                    if a.apply and s.st_gid!=0:
                        os.fchown(fd,504,0)
                        if row['type']!='symlink' and stat.S_IMODE(os.fstat(fd).st_mode)!=m['mode']:os.fchmod(fd,m['mode'])
                        changed+=1
                        if os.fstat(fd).st_gid!=0:raise RuntimeError('Exact group0 restoration failed.')
                finally:
                    if fd is not None:os.close(fd)
                    os.close(rootfd)
    result={'schema':1,'completed_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'mode':'apply' if a.apply else 'dry-run',
        'exact_recovery_records_checked':count,'records_changed':changed,'original_worktrees_touched':False,'plan_sha256':a.plan_sha256,
        'next_step':'Run independent full metadata and native-state verification; ownership change alone does not close recovery acceptance.'}
    if count!=plan['expected_records']:raise RuntimeError('Ownership record count differs.')
    print(json.dumps(result,indent=2))
if __name__=='__main__':main()
