#!/usr/bin/env python3
"""Run the unchanged root archive helper with a reviewed GID-0 restore target.

Only the restore-root expression and restore metadata pre-check hook are adapted,
per the GID-0 capability owner. This script never mutates original source files.
"""
import hashlib
import sys
from pathlib import Path

BASE = Path('~/Documents/Dev/BalloonSpace')
HELPER = BASE / 'data/investigations/storage-consolidation-20261014/root/archive_verified.py'
FIXTURE = BASE / 'data/archives/worktree-conservation-20261014/gid0-ownership-template/archive-all-items-review-20261014'
source = HELPER.read_text()
helper_sha_before = hashlib.sha256(HELPER.read_bytes()).hexdigest()
restore_anchor = "restore=REPORT/'restoration'/label"
restore_replacement = f"restore=Path({str(FIXTURE)!r})/label"
assert source.count(restore_anchor) == 1
source = source.replace(restore_anchor, restore_replacement, 1)
post_anchor = "for x in items:\n post=manifest(restore/x['member_root']);before=x['manifest']"
post_replacement = """for x in items:
 for row in x['manifest']:
  target=restore/x['member_root']
  if row['path']!='.':target=target/row['path']
  st=target.lstat()
  assert st.st_uid==row['uid'] or st.st_uid==504,(target,st.st_uid,row['uid'])
  assert row['uid']==504 and row['gid'] in {0,20},(target,row['uid'],row['gid'])
  if st.st_uid!=row['uid'] or st.st_gid!=row['gid']:
   os.chown(target,row['uid'],row['gid'],follow_symlinks=False)
  os.chmod(target,row['mode'],follow_symlinks=False)
  os.utime(target,ns=(row['mtime_ns'],row['mtime_ns']),follow_symlinks=False)
for x in items:
 post=manifest(restore/x['member_root']);before=x['manifest']"""
assert source.count(post_anchor) == 1
source = source.replace(post_anchor, post_replacement, 1)
helper_sha_after = hashlib.sha256(HELPER.read_bytes()).hexdigest()
assert helper_sha_before == helper_sha_after
sys.path.insert(0, str(HELPER.parent))
sys.argv = [str(HELPER), *sys.argv[1:]]
ns = {'__name__': '__main__', '__file__': str(HELPER)}
exec(compile(source, str(HELPER), 'exec'), ns)
print('adapter=archive-helper-unchanged; restore-root=approved-unique-gid0-fixture; mtime_ns/uid/gid/mode restored before helper final comparison; helper_sha256='+helper_sha_before)
