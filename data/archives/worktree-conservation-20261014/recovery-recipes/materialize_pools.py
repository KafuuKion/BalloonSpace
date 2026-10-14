#!/usr/bin/env python3
"""Conserve unique overlays and materialize recovery bodies from verified archives only.
Source clean tracked bodies are never cloned/copied. Each bundle blob is streamed once.
"""
import datetime,gzip,hashlib,io,json,lzma,os,signal,stat,subprocess,tarfile,time
from pathlib import Path
ROOT=Path('~/Documents/Dev/BalloonSpace')
OUT=ROOT/'data/investigations/storage-consolidation-20261014/worktree-lifecycle'
ARC=ROOT/'data/archives/worktree-conservation-20261014'
BARE=ARC/'recovery-git.git'
FLOOR=10*1024**3+512*1024**2
ENV=dict(os.environ,GIT_CONFIG_NOSYSTEM='1',GIT_CONFIG_GLOBAL='/dev/null',GIT_OPTIONAL_LOCKS='0',GIT_NO_REPLACE_OBJECTS='1',GIT_NO_LAZY_FETCH='1')
for k in ['GIT_DIR','GIT_COMMON_DIR','GIT_OBJECT_DIRECTORY','GIT_ALTERNATE_OBJECT_DIRECTORIES','GIT_INDEX_FILE','GIT_WORK_TREE']:ENV.pop(k,None)
GIT=['/usr/bin/git','-c','core.hooksPath=/dev/null','-c','gc.auto=0','-c','maintenance.auto=false','-c','core.deltaBaseCacheLimit=64m','--git-dir='+str(BARE)]
def utc():return datetime.datetime.now(datetime.timezone.utc).isoformat()
def free():s=os.statvfs(ROOT);return s.f_bavail*s.f_frsize
def guard(extra=0):
    if free()<FLOOR+extra:raise RuntimeError('Owned stage stopped at free-space reserve; all originals retained.')
def digest(p):
    h=hashlib.sha256()
    with p.open('rb') as f:
        for d in iter(lambda:f.read(1024*1024),b''):h.update(d)
    return h.hexdigest()
def pins(s):return (s.st_dev,s.st_ino,s.st_size,stat.S_IMODE(s.st_mode),s.st_uid,s.st_gid,s.st_mtime_ns,s.st_ctime_ns,s.st_flags)
def load_plan():
    summary=json.loads((OUT/'recovery-content-plan-summary.json').read_text());p=ROOT/summary['content_plan_path']
    if digest(p)!=summary['content_plan_sha256']:raise RuntimeError('Content plan changed.')
    with gzip.open(p,'rt') as f:return [json.loads(x) for x in f]
def matched_pin(s,p):
    return all(getattr(s,a)==p[k] for a,k in [('st_dev','device'),('st_ino','inode'),('st_size','size_bytes'),('st_uid','uid'),('st_gid','gid'),('st_mtime_ns','mtime_ns'),('st_ctime_ns','ctime_ns'),('st_flags','flags')]) and stat.S_IMODE(s.st_mode)==p['mode']
class HashReader:
    def __init__(self,fd):self.fd=fd;self.raw=hashlib.sha256();self.bytes=0
    def read(self,n=-1):
        guard();d=os.read(self.fd,n if n>=0 else 1024*1024);self.raw.update(d);self.bytes+=len(d);return d
def archive_values(rows):
    target=ARC/'unique-working-values.tar.xz'
    if target.exists():raise RuntimeError('Prior value archive exists; do not overwrite.')
    values=[x for x in rows if x['source']=='unique-value-archive'];expected={}
    needed={(x['representative']['identity'],x['representative']['path']):x for x in values}
    hs=json.loads((OUT/'file-mapping/source-hashes/summary.json').read_text())
    for tree in hs['inventory']:
        with gzip.open(OUT/'file-mapping/source-hashes'/tree['output_map'],'rt') as f:
            for line in f:
                r=json.loads(line);key=(tree['identity'],r['path'])
                if key in needed:expected[key]=r['source_after_lstat']
    if len(expected)!=len(values):raise RuntimeError('Representative source pins missing.')
    guard(256*1024**2);members=[];startfree=free()
    with target.open('xb') as raw,lzma.LZMAFile(raw,'w',format=lzma.FORMAT_XZ,preset=9) as compressed,tarfile.open(fileobj=compressed,mode='w|',format=tarfile.PAX_FORMAT) as tar:
        for n,row in enumerate(values):
            rep=row['representative'];src=Path(rep['root'])/rep['path'];before=src.lstat()
            if not stat.S_ISREG(before.st_mode) or not matched_pin(before,expected[(rep['identity'],rep['path'])]):raise RuntimeError('Representative changed: '+str(src))
            # Validate every parent without following any symlink.
            fd=os.open(rep['root'],os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW)
            try:
                parts=rep['path'].split('/')
                if any(x in ('','.','..') for x in parts):raise RuntimeError('Unsafe representative path.')
                for part in parts[:-1]:
                    nxt=os.open(part,os.O_RDONLY|os.O_DIRECTORY|os.O_NOFOLLOW,dir_fd=fd);os.close(fd);fd=nxt
                body=os.open(parts[-1],os.O_RDONLY|os.O_NOFOLLOW,dir_fd=fd)
                try:
                    if pins(os.fstat(body))!=pins(before):raise RuntimeError('Representative descriptor changed.')
                    reader=HashReader(body);info=tarfile.TarInfo('values/'+row['sha256']);info.size=row['bytes'];info.mode=0o444;info.uid=os.getuid();info.gid=os.getgid();info.mtime=0
                    tar.addfile(info,reader)
                    if reader.bytes!=row['bytes'] or reader.raw.hexdigest()!=row['sha256']:raise RuntimeError('Representative body differs from sealed source hash.')
                    if pins(os.fstat(body))!=pins(before) or pins(src.lstat())!=pins(before):raise RuntimeError('Representative changed during archive.')
                finally:os.close(body)
            finally:os.close(fd)
            members.append({'name':info.name,'bytes':row['bytes'],'sha256':row['sha256'],'source_stable':True})
            if target.stat().st_size>1024**3:raise RuntimeError('Value archive exceeded 1GiB owned cap.')
            if n%100==0:print(json.dumps({'stage':'value-archive','members':n+1,'free_bytes':free()}),flush=True)
    result={'schema':1,'completed_utc':utc(),'pass':True,'archive_path':str(target.relative_to(ROOT)),'archive_sha256':digest(target),'archive_bytes':target.stat().st_size,
            'member_count':len(members),'member_logical_bytes':sum(x['bytes'] for x in members),'all_representative_hashes_and_source_pins_equal':True,'start_free_bytes':startfree,'end_free_bytes':free(),'members':members}
    (OUT/'value-archive-proof.json').write_text(json.dumps(result,indent=2)+'\n')
    return result
def restore_values(rows):
    proof=json.loads((OUT/'value-archive-proof.json').read_text());source=ROOT/proof['archive_path']
    if digest(source)!=proof['archive_sha256']:raise RuntimeError('Conserved value archive changed.')
    dest=ARC/'restored-value-pool'
    if dest.exists():raise RuntimeError('Existing restored values pool is frozen.')
    guard(proof['member_logical_bytes']+64*1024**2);dest.mkdir()
    expected={x['name']:x for x in proof['members']};seen=[]
    with tarfile.open(source,'r|xz') as tar:
        for m in tar:
            if m.name not in expected or not m.isfile():raise RuntimeError('Unexpected value archive member.')
            e=expected[m.name];p=dest/e['sha256'];h=hashlib.sha256();n=0
            with tar.extractfile(m) as src,p.open('xb') as f:
                while True:
                    guard();d=src.read(1024*1024)
                    if not d:break
                    f.write(d);h.update(d);n+=len(d)
            if n!=e['bytes'] or h.hexdigest()!=e['sha256']:raise RuntimeError('Value restoration body mismatch.')
            os.chmod(p,0o444);seen.append(m.name)
    if sorted(seen)!=sorted(expected):raise RuntimeError('Restored member sets differ.')
    r={'schema':1,'completed_utc':utc(),'pass':True,'restored_exclusively_from_archive':True,'archive_sha256':proof['archive_sha256'],'restored_files':len(seen),'restored_logical_bytes':proof['member_logical_bytes'],'free_bytes':free()}
    (OUT/'value-pool-restoration-proof.json').write_text(json.dumps(r,indent=2)+'\n');print(json.dumps(r),flush=True)
def materialize_git(rows):
    proof=json.loads((OUT/'bundle-isolated-proof.json').read_text())
    if not proof['pass'] or (BARE/'objects/info/alternates').exists():raise RuntimeError('Independent verified bundle store required.')
    dest=ARC/'restored-bundle-blob-pool'
    if dest.exists():raise RuntimeError('Prior bundle pool exists; do not overwrite.')
    blobs=[x for x in rows if x['source']=='verified-shared-bundle'];total=sum(x['bytes'] for x in blobs)
    guard(total+64*1024**2);dest.mkdir();proc=subprocess.Popen(GIT+['cat-file','--batch'],stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.PIPE,env=ENV,start_new_session=True)
    manifest=OUT/'bundle-pool-materialization.jsonl.gz'
    try:
        with gzip.open(manifest,'xt',compresslevel=6) as journal:
            for n,row in enumerate(blobs):
                guard();proc.stdin.write((row['git_blob_sha1']+'\n').encode());proc.stdin.flush()
                header=proc.stdout.readline().decode().strip().split()
                if header!=[row['git_blob_sha1'],'blob',str(row['bytes'])]:raise RuntimeError('Bundle object header mismatch.')
                p=dest/row['sha256'];raw=hashlib.sha256();blob=hashlib.sha1();blob.update(('blob '+str(row['bytes'])+'\0').encode());remaining=row['bytes']
                with p.open('xb') as f:
                    while remaining:
                        guard();d=proc.stdout.read(min(1024*1024,remaining))
                        if not d:raise RuntimeError('Short bundle blob stream.')
                        f.write(d);raw.update(d);blob.update(d);remaining-=len(d)
                if proc.stdout.read(1)!=b'\n' or raw.hexdigest()!=row['sha256'] or blob.hexdigest()!=row['git_blob_sha1']:raise RuntimeError('Recovered bundle body identity mismatch.')
                os.chmod(p,0o444);journal.write(json.dumps({'sha256':row['sha256'],'git_blob_sha1':row['git_blob_sha1'],'bytes':row['bytes'],'source':'independent verified bundle object store','pass':True},separators=(',',':'))+'\n')
                if n%1000==0:print(json.dumps({'stage':'bundle-pool','files':n+1,'free_bytes':free()}),flush=True)
        proc.stdin.close();code=proc.wait();err=proc.stderr.read()
        if code:raise RuntimeError('Bundle cat-file exited '+str(code))
    except BaseException:
        if proc.poll() is None:os.killpg(proc.pid,signal.SIGTERM);proc.wait()
        raise
    result={'schema':1,'completed_utc':utc(),'pass':True,'unique_blob_files':len(blobs),'restored_logical_bytes':total,'bundle_sha256':proof['bundle_sha256'],
            'source_original_file_clones_or_copies':False,'all_raw_sha256_and_git_blob_sha1_equal':True,'journal_sha256':digest(manifest),'free_bytes':free()}
    (OUT/'bundle-pool-proof.json').write_text(json.dumps(result,indent=2)+'\n');print(json.dumps(result),flush=True)
def main():
    import argparse
    p=argparse.ArgumentParser();p.add_argument('stage',choices=['git','archive-values','restore-values']);args=p.parse_args();rows=load_plan()
    {'git':materialize_git,'archive-values':archive_values,'restore-values':restore_values}[args.stage](rows)
if __name__=='__main__':main()
