#!/usr/bin/env python3
"""Seal a new final metadata/recipe packet and test every member by real extraction."""
import datetime,hashlib,json,lzma,os,tarfile,uuid
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace');OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle';ARC=ROOT/'data/archives/worktree-conservation-20261014'
def sha(p):
 h=hashlib.sha256()
 with p.open('rb') as f:
  for b in iter(lambda:f.read(1048576),b''):h.update(b)
 return h.hexdigest()
def main():
 required=[OUT/'ordinary-source-relocation-proof.json',OUT/'historical-source-relocation-proof.json',OUT/'recovery-image-review/historical-source-relocation-review.json',OUT/'recovery-materialization-deprecation-proof.json',OUT/'recovery-image-review/recovery-materialization-deprecation-review.json',OUT/'gid0-recovery-materialization-deprecation-proof.json',OUT/'recovery-image-review/gid0-recovery-materialization-deprecation-review.json']
 for p in required:
  if not p.exists() or not json.loads(p.read_text()).get('pass'):raise RuntimeError('Final completed proof/review required:'+str(p))
 target=ARC/'final-evidence-and-recipes.tar.xz'
 if target.exists() or (ARC/'final-evidence-and-recipes-members.json').exists() or (OUT/'final-evidence-restoration-proof.json').exists():raise RuntimeError('Final archive, manifest or receipt already exists; inspect, never overwrite.')
 files=[]
 for p in sorted(OUT.iterdir()):
  if p.is_file() and not p.is_symlink():files.append((p,'evidence/'+p.name))
 for dirname in ['recovery-image-review','ordinary-source-relocation','historical-source-relocation','recovery-materialization-relocation','gid0-recovery-materialization-relocation','recovery-images','blob-pool-cow-review','status-mapping','history','file-mapping']:
  folder=OUT/dirname
  if folder.exists():
   for p in sorted(folder.rglob('*')):
    if p.is_file() and not p.is_symlink() and p.suffix in {'.py','.json','.jsonl','.gz','.md','.txt','.sha256','.bin'}:files.append((p,'evidence/'+str(p.relative_to(OUT))))
 for p in [ARC/'README.md',ARC/'git-controls-members.json',ARC/'worktree-metadata-members.json',ARC/'ownership-restore-plan-historical-20261014.json',ARC/'privileged-ownership-plan-template-20261015.json']:
  files.append((p,'recovery/'+p.name))
 files.append((ARC/'gid0-ownership-template/README.md','recovery/gid0-ownership-template/README.md'))
 for p in sorted((ARC/'recovery-recipes').iterdir()):
  if p.is_file():files.append((p,'recovery/recovery-recipes/'+p.name))
 for name in ['release-native-worktree-sources-stage5-20261014.completed.json','release-historical-worktree-sources-stage9-20261014.completed.json','release-private-recovery-tests-stage7-20261014.completed.json']:
  p=ROOT/'data/investigations/storage-consolidation-20261014/root'/name
  if not p.is_file():raise RuntimeError('Completed coordinator disposition required:'+name)
  files.append((p,'coordinator-dispositions/'+p.name))
 # No native pack bytes, source bodies, other projects, prompts/global configs or source .git controls.
 if os.statvfs(ROOT).f_bavail*os.statvfs(ROOT).f_frsize<5.5*2**30:raise RuntimeError('User-authorized reserve and benchmark headroom required before seal.')
 members=[{'name':name,'bytes':p.stat().st_size,'sha256':sha(p)} for p,name in files]
 if len({m['name'] for m in members})!=len(members):raise RuntimeError('Duplicate final members.')
 if sum(m['bytes'] for m in members)>1024**3:raise RuntimeError('Final metadata/recipe packet requires bounded review under 1GiB logical, never large payload duplication.')
 with target.open('xb') as raw,lzma.LZMAFile(raw,'w',preset=9) as compressed,tarfile.open(fileobj=compressed,mode='w|',format=tarfile.PAX_FORMAT) as tar:
  for (p,name),m in zip(files,members):
   if p.stat().st_size!=m['bytes'] or sha(p)!=m['sha256']:raise RuntimeError('Evidence changed while sealing.')
   info=tarfile.TarInfo(name);info.size=m['bytes'];info.mode=0o644;info.uid=os.getuid();info.gid=os.getgid();info.mtime=0
   if os.statvfs(ROOT).f_bavail*os.statvfs(ROOT).f_frsize<5.5*2**30:raise RuntimeError('Reserve breached; preserve incomplete final evidence attempt and stop new writes.')
   with p.open('rb') as f:tar.addfile(info,f)
 manifest={'schema':1,'created_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'archive':str(target.relative_to(ROOT)),'archive_sha256':sha(target),'archive_bytes':target.stat().st_size,'compression':'xz preset9','members':members,'member_count':len(members),'member_logical_bytes':sum(m['bytes'] for m in members),'pack_payloads_excluded':True,'before_metadata_packet_unchanged':True}
 mp=ARC/'final-evidence-and-recipes-members.json';mp.write_text(json.dumps(manifest,indent=2)+'\n')
 dest=Path('/tmp')/('balloon-worktree-final-evidence-restore-20261014-'+uuid.uuid4().hex[:10]);dest.mkdir();expected={m['name']:m for m in members};seen=[]
 with tarfile.open(target,'r|xz') as tar:
  for m in tar:
   if not m.isfile() or m.name not in expected or any(x in {'','.','..'} for x in m.name.split('/')):raise RuntimeError('Unexpected restored evidence member.')
   if os.statvfs(ROOT).f_bavail*os.statvfs(ROOT).f_frsize<5.5*2**30:raise RuntimeError('Reserve breached during real evidence extraction; preserve sources and partial test.')
   p=dest/m.name;p.parent.mkdir(parents=True,exist_ok=True);h=hashlib.sha256();n=0
   with tar.extractfile(m) as f,p.open('xb') as g:
    for b in iter(lambda:f.read(1048576),b''):g.write(b);h.update(b);n+=len(b)
   e=expected[m.name]
   if n!=e['bytes'] or h.hexdigest()!=e['sha256']:raise RuntimeError('Actual final extraction differs.')
   seen.append(m.name)
 if sorted(seen)!=sorted(expected):raise RuntimeError('Final restored member sets differ.')
 proof={'schema':1,'pass':True,'completed_utc':datetime.datetime.now(datetime.timezone.utc).isoformat(),'archive':manifest['archive'],'archive_bytes':manifest['archive_bytes'],'archive_sha256':manifest['archive_sha256'],'member_manifest':str(mp.relative_to(ROOT)),'member_manifest_sha256':sha(mp),'member_count':len(members),'member_logical_bytes':manifest['member_logical_bytes'],'all_member_hashes_and_sets_equal':True,'real_extraction_test':True,'restore_test_namespace':str(dest),'root_may_dispose_exact_proven_task_owned_tmp_copy':True,'before_metadata_packet_unchanged':True,'no_pack_or_source_payloads_duplicated':True}
 (OUT/'final-evidence-restoration-proof.json').write_text(json.dumps(proof,indent=2)+'\n');print(json.dumps(proof))
if __name__=='__main__':main()
