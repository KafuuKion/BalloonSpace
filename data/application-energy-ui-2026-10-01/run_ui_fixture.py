"""Owned build17 native UI fixture; no performance sampling or screen capture."""
from pathlib import Path
import hashlib,json,socket,subprocess,time,os
from datetime import datetime,timezone
ROOT=Path(__file__).resolve().parents[2]; HERE=Path(__file__).resolve().parent
PRIVATE=HERE/'local-runtime'; APP=ROOT/'build/BalloonSpace-2.1.0.app'; BINARY=APP/'Contents/MacOS/BalloonSpace'
SUPPORT=Path.home()/'Library/Application Support/BalloonSpace'
assert not (HERE/'execution.json').exists()
assert subprocess.run(['pgrep','-x','BalloonSpace'],capture_output=True).returncode==1
assert hashlib.sha256(BINARY.read_bytes()).hexdigest()=='38e3e444f5e069e37584fa710f372ccdd60094c6f47dac66d85fcebd4f35c5de'
PRIVATE.mkdir(parents=True)
original={name:(SUPPORT/name).read_bytes() for name in ['settings.json','world.json']}
for name,data in original.items():(PRIVATE/(name+'.original.bytes')).write_bytes(data)
stamp=lambda:datetime.now(timezone.utc).isoformat()
report={'started_at':stamp(),'expected_revision':'5621d86','app_version':'2.1.0build17','app_sha256':hashlib.sha256(BINARY.read_bytes()).hexdigest(),'performance_sampling':False,'screen_capture':False,'new_permissions':False,'checks':[]}
def save(): (HERE/'execution.json').write_text(json.dumps(report,ensure_ascii=False,indent=2)+'\n')
def request(command,args=None):
 with socket.socket(socket.AF_UNIX,socket.SOCK_STREAM) as s:
  s.settimeout(3);s.connect(str(SUPPORT/'control.sock'));s.sendall((json.dumps({'command':command,'args':args or {}})+'\n').encode());out=bytearray()
  while not out.endswith(b'\n'):
   chunk=s.recv(65536);assert chunk;out.extend(chunk)
  value=json.loads(out);assert value['ok'],value;return value['result']
def own_alive():
 pid=report.get('owned_pid');return pid is not None and subprocess.run(['kill','-0',str(pid)],capture_output=True).returncode==0
def functional_state(label):
 p=request('ping');s=request('settings.get',{'key':'applicationEnergySourceRetained'})
 value={k:p[k] for k in ['powerLevel','powerExplanation','build']};value.update(s)
 report[label]=value;save();return value
try:
 settings=json.loads(original['settings.json'])
 for key in ['powerSavingNoBalloonsEnabled','powerSavingScreenLockEnabled','powerSavingFullscreenEnabled','powerSavingQuietMotionEnabled','powerSavingSpaceHiddenEnabled','powerSavingThermalEnabled','energySavingModeManualEnabled','energySavingModeOnBatteryEnabled','energySavingModeLowPowerEnabled','windowLighting']:settings[key]=False
 settings.update(applicationEnergySavingTargetBundleIdentifiers=['dev.kion.balloonspace.ui-fixture.target-not-running'],applicationEnergySavingBehavior='freeze',applicationEnergySourceAutoDeactivate=False,applicationEnergySourceRetained=True,showDockIcon=True)
 (SUPPORT/'settings.json').write_text(json.dumps(settings))
 subprocess.run(['open','-n','-a',str(APP)],check=True,capture_output=True)
 deadline=time.monotonic()+15
 while time.monotonic()<deadline:
  ids=subprocess.run(['pgrep','-x','BalloonSpace'],capture_output=True,text=True).stdout.split()
  if len(ids)==1:
   pid=int(ids[0]);comm=subprocess.check_output(['ps','-p',str(pid),'-o','command='],text=True).strip();assert comm.startswith(str(BINARY)),comm;report['owned_pid']=pid
   try:
    state=functional_state('initial_state')
    if state['build'].startswith('5621d86') and state['powerLevel']=='frozen' and state['applicationEnergySourceRetained'] is True:break
   except (ConnectionError,FileNotFoundError,socket.timeout):pass
  time.sleep(.1)
 else:raise AssertionError('owned App retained energy fixture failed to become ready')
 report['checks'].append({'name':'retained-source-starts-frozen','passed':True})
 subprocess.run(['open','-a',str(APP)],check=True,capture_output=True)
 report['ready_for_ui']=True;save();print('ENERGY_UI_READY',flush=True)
 deadline=time.monotonic()+600
 while time.monotonic()<deadline and own_alive() and not (PRIVATE/'stop.flag').exists():time.sleep(.25)
 if own_alive():functional_state('end_state')
 report['status']='fixture-ended'
except BaseException as error:
 report['status']='failed';report['failure']=repr(error);raise
finally:
 if own_alive():
  try:request('quit')
  except (ConnectionError,FileNotFoundError,socket.timeout,AssertionError) as error:report['quit_error']=repr(error)
  deadline=time.monotonic()+15
  while own_alive() and time.monotonic()<deadline:time.sleep(.1)
 report['no_live_app']=subprocess.run(['pgrep','-x','BalloonSpace'],capture_output=True).returncode==1
 if report['no_live_app']:
  for name,data in original.items():
   (PRIVATE/(name+'.post-exit.bytes')).write_bytes((SUPPORT/name).read_bytes());(SUPPORT/name).write_bytes(data)
  report['original_files_restored']=all((SUPPORT/name).read_bytes()==data for name,data in original.items())
 report['finished_at']=stamp();save();print(json.dumps({k:report.get(k) for k in ['status','no_live_app','original_files_restored','failure']},ensure_ascii=False),flush=True)
