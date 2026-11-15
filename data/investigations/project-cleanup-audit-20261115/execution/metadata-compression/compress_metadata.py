#!/usr/bin/env python3
import ctypes,datetime,hashlib,json,os,pathlib,shutil,stat,subprocess,tempfile,time
ROOT=pathlib.Path('~/Documents/Dev/BalloonSpace'); TOP=ROOT/'data/investigations/project-cleanup-audit-20261115'; OUT=TOP/'execution/metadata-compression'; DEPR=ROOT/'__deprecated/project-cleanup-20261115/compressed-metadata';X='/opt/homebrew/bin/xz'; LIMIT=10*1024**3;THRESH=256*1024
patterns=['*scan.ndjson','raw/**/*','execution/git-transaction/run-final/source-physical-objects.json','execution/git-transaction/run-final/pack-keep-oids.json','execution/git-transaction/run-final/tree-map.json','execution/git-transaction/run-final/inverse-map.json','preservation/legacy-git/snapshots/*.jsonl','preservation/legacy-git/event-summaries/*.json','preservation/runs/20261115T101325Z-8a8af3c4/*.jsonl']
def sha(path):
 h=hashlib.sha256()
 with path.open('rb') as f:
  for c in iter(lambda:f.read(4*1024*1024),b''):h.update(c)
 return h.hexdigest()
def meta(p):
 s=os.lstat(p);return {'device':s.st_dev,'inode':s.st_ino,'mode':stat.S_IMODE(s.st_mode),'size':s.st_size,'mtime_ns':s.st_mtime_ns,'allocated':s.st_blocks*512}
def move(a,b):
 b.parent.mkdir(parents=True,exist_ok=True)
 fn=ctypes.CDLL(None,use_errno=True).renamex_np;fn.argtypes=[ctypes.c_char_p,ctypes.c_char_p,ctypes.c_uint];fn.restype=ctypes.c_int
 if fn(os.fsencode(a),os.fsencode(b),4):
  n=ctypes.get_errno();raise OSError(n,os.strerror(n),str(a))
def log(row):
 with (OUT/'journal.jsonl').open('a') as f:f.write(json.dumps(row,ensure_ascii=False)+'\n');f.flush();os.fsync(f.fileno())
def main():
 if (OUT/'receipt.json').exists() or (OUT/'journal.jsonl').exists():raise RuntimeError('prior run exists; inspect before any continuation')
 start=time.time();free_before=shutil.disk_usage(ROOT).free; paths=sorted(set(p for pat in patterns for p in TOP.glob(pat) if p.is_file() and not p.is_symlink() and p.suffix!='.xz' and p.stat().st_size>=THRESH))
 rows=[];skipped=[];failures=[]
 for i,src in enumerate(paths,1):
  rel=src.relative_to(TOP);carrier=pathlib.Path(str(src)+'.xz');side=pathlib.Path(str(carrier)+'.meta.json'); tmp=None
  try:
   m=meta(src);free=shutil.disk_usage(ROOT).free
   if free<LIMIT+2*m['size']+100*1024**2:raise RuntimeError('free space floor/capacity')
   if carrier.exists() or side.exists():skipped.append({'source':str(src),'reason':'existing carrier or sidecar; not overwritten'});continue
   print(f'{i}/{len(paths)} {rel} {m["size"]}',flush=True)
   digest=sha(src)
   if meta(src)!=m:raise RuntimeError('source changed during SHA')
   fd=os.open(carrier,os.O_WRONLY|os.O_CREAT|os.O_EXCL,0o600)
   with os.fdopen(fd,'wb') as f:
    proc=subprocess.run([X,'-9','-T1','-c','--',str(src)],stdout=f,stderr=subprocess.PIPE);f.flush();os.fsync(f.fileno())
   if proc.returncode:raise RuntimeError('xz failed '+proc.stderr.decode(errors='replace')[-1000:])
   if meta(src)!=m:raise RuntimeError('source changed during compression')
   fd,name=tempfile.mkstemp(prefix='balloon-metadata-restore-');tmp=pathlib.Path(name)
   with os.fdopen(fd,'wb') as f:
    proc=subprocess.run([X,'-dc','--',str(carrier)],stdout=f,stderr=subprocess.PIPE);f.flush();os.fsync(f.fileno())
   if proc.returncode:raise RuntimeError('restore failed '+proc.stderr.decode(errors='replace')[-1000:])
   if sha(tmp)!=digest:raise RuntimeError('restore SHA mismatch')
   os.chmod(tmp,m['mode']);os.utime(tmp,ns=(m['mtime_ns'],m['mtime_ns']))
   tm=meta(tmp)
   if tm['size']!=m['size'] or tm['mtime_ns']!=m['mtime_ns'] or tm['mode']!=m['mode']:raise RuntimeError('restore metadata mismatch')
   if meta(src)!=m:raise RuntimeError('source changed before move')
   orig=DEPR/'original'/rel;restored=DEPR/'independent-restore'/rel
   if os.path.lexists(orig) or os.path.lexists(restored):raise RuntimeError('destination exists')
   record={'source':str(src),'carrier':str(carrier),'sidecar':str(side),'original_to':str(orig),'restore_to':str(restored),'source_sha256':digest,'source_metadata':m,'carrier_bytes':carrier.stat().st_size,'carrier_allocated_bytes':meta(carrier)['allocated'],'restore_verified_sha256':digest,'restore_metadata':tm,'status':'verified_ready'}
   with side.open('x') as f:json.dump(record,f,ensure_ascii=False,indent=2);f.write('\n');f.flush();os.fsync(f.fileno())
   log({'event':'verified_before_move',**record});move(src,orig);log({'event':'source_moved','source':str(src),'destination':str(orig)})
   move(tmp,restored);tmp=None;record['status']='complete';log({'event':'restore_moved','source':str(src),'destination':str(restored)});rows.append(record)
  except Exception as ex:
   failure={'source':str(src),'error':str(ex),'carrier':str(carrier),'temporary_restore':str(tmp) if tmp else None};failures.append(failure);log({'event':'failed',**failure});print('FAILED',failure,flush=True);break
  if i%10==0:print('progress',i,'/',len(paths),'free',shutil.disk_usage(ROOT).free,flush=True)
 receipt={'started':datetime.datetime.fromtimestamp(start).astimezone().isoformat(),'finished':datetime.datetime.now().astimezone().isoformat(),'scope':patterns,'planned_count':len(paths),'completed_count':len(rows),'skipped':skipped,'failures':failures,'logical_bytes_moved_originals':sum(x['source_metadata']['size'] for x in rows),'allocated_bytes_moved_originals':sum(x['source_metadata']['allocated'] for x in rows),'allocated_bytes_carriers':sum(x['carrier_allocated_bytes'] for x in rows),'free_before':free_before,'free_after':shutil.disk_usage(ROOT).free,'same_volume_move_physical_reclamation':0,'items':rows}
 (OUT/'receipt.json').write_text(json.dumps(receipt,ensure_ascii=False,indent=2)+'\n');print('DONE',json.dumps({k:v for k,v in receipt.items() if k not in ('items','scope')}),flush=True)
 if failures:raise SystemExit(1)
if __name__=='__main__':main()
