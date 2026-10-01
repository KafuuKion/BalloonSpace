import json,hashlib,os,socket,subprocess,time
from pathlib import Path
from datetime import datetime,timezone
ROOT=Path(__file__).resolve().parents[2]; HERE=Path(__file__).resolve().parent
PRIVATE=HERE/'local-runtime'/'launchservices-state-run'; PRIVATE.mkdir(parents=True)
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
 launch=subprocess.run(['open','-n','-a',str(APP)],capture_output=True,text=True,timeout=15)
 report['launchservices_open']={'exit_code':launch.returncode,'stderr':launch.stderr}
 assert launch.returncode==0
 deadline=time.monotonic()+15
 while time.monotonic()<deadline:
  listed=subprocess.run(['pgrep','-x','BalloonSpace'],capture_output=True,text=True)
  ids=listed.stdout.split()
  if len(ids)==1:
   pid=int(ids[0]); command=subprocess.check_output(['ps','-p',str(pid),'-o','command='],text=True).strip()
   assert command.startswith(str(BINARY)), command
   report['owned_pid']=pid; break
  time.sleep(.1)
 else: raise AssertionError('no uniquely owned App after open')
 deadline=time.monotonic()+15
 while time.monotonic()<deadline:
  try:
   if request('ping')['pong']: break
  except (ConnectionError,FileNotFoundError,socket.timeout): time.sleep(.1)
 else: raise AssertionError('startup failed')
 time.sleep(.5)
 status=request('statusbar'); report['statusbar_state']=status
 (HERE/'launchservices-statusbar-state.json').write_text(json.dumps(status,ensure_ascii=False,indent=2)+'\n')
 completed=subprocess.run([str(ROOT/'.build-menu-icon-probe/window-info'),str(report['owned_pid'])],capture_output=True,text=True,timeout=15)
 (HERE/'launchservices-owned-window.stderr.log').write_text(completed.stderr)
 assert completed.returncode==0,completed.stderr
 parsed=json.loads(completed.stdout); (HERE/'launchservices-owned-window-info.json').write_text(json.dumps(parsed,ensure_ascii=False,indent=2)+'\n')
 report.update(windows_read_only=parsed)
 report['menu_check_available']=True
 print('MENU_CHECK_AVAILABLE',flush=True)
 time.sleep(35)
finally:
 if report.get('owned_pid'):
  try: request('quit')
  except (AssertionError,ConnectionError,FileNotFoundError,socket.timeout) as error: report['quit_response_error']=type(error).__name__
  deadline=time.monotonic()+15
  while time.monotonic()<deadline:
   if subprocess.run(['kill','-0',str(report['owned_pid'])],capture_output=True).returncode!=0: break
   time.sleep(.1)
  else: report['cleanup_error']='owned process did not exit'
 if log: log.close()
 report['no_live_app']=subprocess.run(['pgrep','-x','BalloonSpace'],capture_output=True).returncode==1
 if report['no_live_app']:
  for name,data in original.items():
   (PRIVATE/(name+'.post-exit.bytes')).write_bytes((SUPPORT/name).read_bytes()); (SUPPORT/name).write_bytes(data)
  report['original_files_restored']=all((SUPPORT/name).read_bytes()==data for name,data in original.items())
 report['finished_at_utc']=datetime.now(timezone.utc).isoformat(); (HERE/'launchservices-state-execution.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n'); print(json.dumps(report,ensure_ascii=False))
