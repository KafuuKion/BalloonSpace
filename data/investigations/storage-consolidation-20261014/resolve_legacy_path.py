#!/usr/bin/env python3
"""Read-only lookup for frozen historical paths; never restores over live files."""
import argparse,json
from pathlib import Path
HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[2]
def absolute(p):
 p=Path(p);return p if p.is_absolute() else ROOT/p
def within(p,base):
 try:return p.relative_to(base)
 except ValueError:return None
def resolve(raw):
 p=absolute(raw)
 # Valuable cold originals resolve to a verified archive, never to disposable copies.
 recovery=json.loads((HERE/'archive-recovery-index.json').read_text())
 for a in recovery['new_verified_cold_archives']:
  for s in a['sources']:
   suffix=within(p,absolute(s['old']))
   if suffix is not None:return {'kind':'verified_cold_archive','archive':str(absolute(a['archive'])),'member':str(Path(s['member_root'])/suffix),'sha256':a['sha256'],'recovery_entry':str(absolute(a['recovery_entry']))}
 for row in json.loads((HERE/'root/duplicate-export-verification.json').read_text()):
  suffix=within(p,Path(row['duplicate']))
  if suffix is not None:return {'kind':'retained_duplicate','path':str(Path(row['retained'])/suffix),'sha256':row['sha256']}
 rows=json.loads((HERE/'migration-ledger.json').read_text())['ordinary_moves']
 git=json.loads((HERE/'git/worktree-relocation-map.json').read_text())['mappings']
 maps=[(absolute(r['old']),absolute(r['new'])) for r in rows]+[(absolute(r['source']),absolute(r['destination'])) for r in git]
 seen=set()
 for _ in range(16):
  if str(p) in seen:raise ValueError('mapping cycle')
  seen.add(str(p));hits=[(len(src.parts),src,dst,within(p,src)) for src,dst in maps if within(p,src) is not None]
  if not hits:break
  _,src,dst,suffix=max(hits,key=lambda x:x[0]);p=dst/suffix
 if within(p,ROOT/'__deprecated') is not None:
  return {'kind':'disposable_or_rebuildable','path_at_migration':str(p),'exists_now':p.exists(),'instruction':'No rollback guarantee. Use cache provenance/rebuild recipe or retained canonical duplicate; do not depend on this path.'}
 return {'kind':'current_path','path':str(p),'exists':p.exists()}
if __name__=='__main__':
 ap=argparse.ArgumentParser(description=__doc__);ap.add_argument('old_path');a=ap.parse_args();print(json.dumps(resolve(a.old_path),ensure_ascii=False,indent=2))
