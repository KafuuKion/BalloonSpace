#!/usr/bin/env python3
"""Preserve selected cold inputs using xz -9; full member/hash/restore test before disposal."""
from pathlib import Path
import sys,os,json,time,tarfile,subprocess,hashlib,stat
from migrate import manifest,digest
BASE=Path('~/Documents/Dev/BalloonSpace');REPORT=BASE/'data/investigations/storage-consolidation-20261014/root'
label=sys.argv[1]; sources=[Path(x).resolve() for x in sys.argv[2:]]
assert len({p.name for p in sources})==len(sources),'archive names collision'
a=BASE/'data/archives'/label;a.mkdir(parents=True,exist_ok=False)
archive=a/(label+'.tar.xz');restore=REPORT/'restoration'/label;restore.mkdir(parents=True,exist_ok=False)
items=[]
for p in sources:
 assert p.is_relative_to(BASE) and p.exists()
 items.append({'source':str(p.relative_to(BASE)),'member_root':p.name,'manifest':manifest(p)})
logical=sum(r.get('bytes',0) for x in items for r in x['manifest'])
assert os.statvfs(BASE).f_bavail*os.statvfs(BASE).f_frsize-logical*2>10*1024**3,'reserve'
(a/'source-manifest.json').write_text(json.dumps({'schema':1,'items':items},indent=2)+'\n')
with archive.open('xb') as outf:
 proc=subprocess.Popen(['/opt/homebrew/bin/xz','-9','-c','-T1'],stdin=subprocess.PIPE,stdout=outf)
 with tarfile.open(fileobj=proc.stdin,mode='w|',format=tarfile.PAX_FORMAT) as t:
  for p in sources:t.add(p,arcname=p.name,recursive=True)
 proc.stdin.close();assert proc.wait()==0
subprocess.run(['/opt/homebrew/bin/xz','-t',str(archive)],check=True)
with tarfile.open(archive) as t:
 members=t.getmembers(); expected={x['member_root']+('/'+r['path'] if r['path']!='.' else ''):r for x in items for r in x['manifest']}
 actual={m.name for m in members};assert actual==set(expected),(actual^set(expected))
 for m in members:
  r=expected[m.name];assert m.mode==r['mode']
  if r['type']=='file':assert m.isfile() and m.size==r['bytes'] and hashlib.sha256(t.extractfile(m).read()).hexdigest()==r['sha256']
  elif r['type']=='link':assert m.issym() and m.linkname==r['target']
  else:assert m.isdir()
 t.extractall(restore,filter='fully_trusted')
for x in items:
 post=manifest(restore/x['member_root']);before=x['manifest']
 keys=['path','mode','uid','gid','type','target','bytes','sha256']
 assert [{k:r[k] for k in keys if k in r} for r in post]==[{k:r[k] for k in keys if k in r} for r in before],'restore mismatch'
receipt={'schema':1,'label':label,'archive':str(archive.relative_to(BASE)),'sha256':digest(archive),'archive_bytes':archive.stat().st_size,'logical_bytes':logical,'member_count':len(members),'members':sorted(actual),'xz_integrity':True,'member_hash_verification':True,'full_restore':True,'restore_root':str(restore.relative_to(BASE)),'time':time.time()}
(a/'verification.json').write_text(json.dumps(receipt,indent=2)+'\n')
(a/'SHA256SUMS').write_text(receipt['sha256']+'  '+archive.name+'\n')
(a/'README.md').write_text('# '+label+'\n\nVerified xz -9 cold preservation. Original data may be deleted only after this archive, source-manifest.json and verification.json are preserved. Full inventory and per-file hashes verified, then extracted into a fresh directory and checked byte-for-byte with modes and owners.\n\nRestore into a new empty directory with `tar -xJpf '+archive.name+' -C <empty-directory>`. Check all paths/types/modes and SHA-256 against source-manifest.json. Never extract over the live project or execute archived binaries during verification.\n\nSource paths in the manifest describe provenance before consolidation, not current invocation locations. Recovery limitations: file contents, links, mode, uid/gid and inventory checked; ACLs/extended attributes are not promised by this Python archive.\n')
print(json.dumps(receipt),flush=True)
