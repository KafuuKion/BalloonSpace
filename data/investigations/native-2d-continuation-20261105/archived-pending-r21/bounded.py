"""One owned process group at a time, bounded, preserve every failed attempt."""
from pathlib import Path
import datetime,json,os,signal,subprocess,time

def run(out,role,argv,env,cwd=None,seconds=180,limit=128*1024**2):
 out=Path(out);out.mkdir(parents=True,exist_ok=True);prefix=out/role
 assert not prefix.with_suffix('.process.json').exists(),'one attempt only'
 rec={'role':role,'argv':list(map(str,argv)),'cwd':str(cwd) if cwd else None,'startedUTC':datetime.datetime.now(datetime.timezone.utc).isoformat(),'deadlineSeconds':seconds,'signals':[],'denials':[]}
 def save():prefix.with_suffix('.process.json').write_text(json.dumps(rec,indent=2)+'\n')
 with prefix.with_suffix('.stdout').open('xb') as a,prefix.with_suffix('.stderr').open('xb') as b:
  child=subprocess.Popen(list(map(str,argv)),env=env,cwd=cwd,stdout=a,stderr=b,start_new_session=True)
  rec.update(pid=child.pid,pgid=child.pid,status='OWNED_RUNNING');save();started=time.monotonic();error=None
  try:
   while child.poll() is None:
    assert time.monotonic()-started<seconds,'bounded process deadline'
    assert sum(p.stat().st_size for p in [prefix.with_suffix('.stdout'),prefix.with_suffix('.stderr')])<limit,'output budget'
    s=os.statvfs(out);assert s.f_bavail*s.f_frsize>=10*1024**3,'free floor'
    try:child.wait(timeout=.5)
    except subprocess.TimeoutExpired:pass
  except BaseException as e:error=repr(e)
  if child.poll() is None:
   try:os.killpg(child.pid,signal.SIGTERM);rec['signals'].append('SIGTERM')
   except ProcessLookupError:pass
   except PermissionError as e:rec['denials'].append({'action':'SIGTERM owned group','reason':repr(e)})
   try:child.wait(timeout=5)
   except subprocess.TimeoutExpired:
    if not rec['denials']:
     try:os.killpg(child.pid,signal.SIGKILL);rec['signals'].append('SIGKILL')
     except ProcessLookupError:pass
     except PermissionError as e:rec['denials'].append({'action':'SIGKILL owned group','reason':repr(e)})
     try:child.wait(timeout=5)
     except subprocess.TimeoutExpired:pass
  code=child.poll();absent=False
  try:os.killpg(child.pid,0)
  except ProcessLookupError:absent=True
  except PermissionError as e:rec['denials'].append({'action':'signal0 owned group','reason':repr(e)})
  rec.update(exitCode=code,groupAbsent=absent,seconds=time.monotonic()-started,error=error,status='ENDED_CONFIRMED' if code is not None and absent and not rec['denials'] else 'PENDING_UNCONFIRMED');save()
  if rec['status']!='ENDED_CONFIRMED':
   marker=Path('/tmp/balloon-core-build.app-input-unresolved.json')
   with marker.open('x') as f:json.dump(rec,f,indent=2)
   raise RuntimeError('Owned process unresolved; no retry, marker '+str(marker))
  assert error is None,error
 return rec
