import json,hashlib,os,socket,subprocess,time
from pathlib import Path
from datetime import datetime,timezone
ROOT=Path(__file__).resolve().parents[3]; HERE=Path(__file__).resolve().parent
PRIVATE=HERE/'local-runtime'/'statusbar-state-run'; PRIVATE.mkdir(parents=True)
APP=ROOT/'.build-menu-status-diagnostic/BalloonSpaceMenuDiagnostic.app'; BINARY=APP/'Contents/MacOS/BalloonSpace'
SUPPORT=Path.home()/'Library/Application Support/BalloonSpace'
assert subprocess.run(['pgrep','-x','BalloonSpace'],capture_output=True).returncode==1
original={name:(SUPPORT/name).read_bytes() for name in ['settings.json','world.json']}
for name,data in original.items(): (PRIVATE/(name+'.original.bytes')).write_bytes(data)
report={'started_at_utc':datetime.now(timezone.utc).isoformat(),'app_sha256':hashlib.sha256(BINARY.read_bytes()).hexdigest(),'screenshots':False,'performance_sampling':False,'new_permissions':False}
process=None; log=None

def request(command):
 with socket.socket(socket.AF_UNIX,socket.SOCK_STREAM) as s:
  s.settimeout(2); s.connect(str(SUPPORT/'control.sock')); s.sendall((json.dumps({'command':command})+'\n').encode()); out=bytearray()
  while not out.endswith(b'\n'):
   chunk=s.recv(65536); assert chunk; out.extend(chunk)
  response=json.loads(out); assert response['ok']; return response['result']

try:
 settings=json.loads(original['settings.json']); settings['windowLighting']=False
 assert settings['showMenuBarIcon'] is True
 (SUPPORT/'settings.json').write_text(json.dumps(settings))
 env=os.environ.copy()
 for name in list(env):
  if name.startswith(('BALLOON_','WORLD2_','G_PRODUCT_')): env.pop(name)
 log=(PRIVATE/'app.log').open('wb'); process=subprocess.Popen([str(BINARY)],stdout=log,stderr=subprocess.STDOUT,env=env)
 deadline=time.monotonic()+15
 while time.monotonic()<deadline:
  try:
   if request('ping')['pong']: break
  except (ConnectionError,FileNotFoundError,socket.timeout): time.sleep(.1)
 else: raise AssertionError('startup failed')
 time.sleep(.5)
 status=request('statusbar'); report['statusbar_state']=status
 (HERE/'statusbar-state.json').write_text(json.dumps(status,ensure_ascii=False,indent=2)+'\n')
 completed=subprocess.run([str(ROOT/'.build-menu-icon-probe/window-info'),str(process.pid)],capture_output=True,text=True,timeout=15)
 (HERE/'statusbar-owned-window.stderr.log').write_text(completed.stderr)
 assert completed.returncode==0,completed.stderr
 parsed=json.loads(completed.stdout); (HERE/'statusbar-owned-window-info.json').write_text(json.dumps(parsed,ensure_ascii=False,indent=2)+'\n')
 report.update(owned_pid=process.pid,windows_read_only=parsed)
 request('quit'); report['exit_code']=process.wait(timeout=15); assert report['exit_code']==0
finally:
 if process is not None and process.poll() is None:
  try: request('quit'); process.wait(timeout=15)
  except BaseException as error: report['cleanup_error']=repr(error)
 if log: log.close()
 if process is None or process.poll() is not None:
  for name,data in original.items():
   (PRIVATE/(name+'.post-exit.bytes')).write_bytes((SUPPORT/name).read_bytes()); (SUPPORT/name).write_bytes(data)
  report['original_files_restored']=all((SUPPORT/name).read_bytes()==data for name,data in original.items())
 report['no_live_app']=subprocess.run(['pgrep','-x','BalloonSpace'],capture_output=True).returncode==1
 report['finished_at_utc']=datetime.now(timezone.utc).isoformat(); (HERE/'statusbar-state-execution.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n'); print(json.dumps(report,ensure_ascii=False))
