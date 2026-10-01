import json,os,subprocess,hashlib,time,shutil,plistlib
from pathlib import Path
from datetime import datetime,timezone
ROOT=Path(__file__).resolve().parents[2]; HERE=Path(__file__).resolve().parent
SOURCE=HERE/'local-builds/diagnostic-source'; SCRATCH=ROOT/'.build-menu-status-diagnostic'
MANIFEST=json.loads((HERE/'diagnostic-source-manifest.json').read_text())
assert all(hashlib.sha256((SOURCE/p).read_bytes()).hexdigest()==v for p,v in MANIFEST['source_sha256'].items())
report={'status':'running','started_at_utc':datetime.now(timezone.utc).isoformat(),'baseline':'859bb58','configuration':'debug','build_jobs':4,'performance_measurement':False}
with (HERE/'diagnostic-build.log').open('wb') as log:
 result=subprocess.run(['swift','build','--package-path',str(SOURCE),'--scratch-path',str(SCRATCH),'--disable-sandbox','--jobs','4'],stdout=log,stderr=subprocess.STDOUT,timeout=300)
report['build_exit_code']=result.returncode
if result.returncode != 0:
 report.update(status='build-failed',finished_at_utc=datetime.now(timezone.utc).isoformat())
 (HERE/'diagnostic-build-execution.json').write_text(json.dumps(report,indent=2)+'\n')
 raise SystemExit(result.returncode)
bin_path=Path(subprocess.check_output(['swift','build','--package-path',str(SOURCE),'--scratch-path',str(SCRATCH),'--show-bin-path'],text=True).strip())
app=SCRATCH/'BalloonSpaceMenuDiagnostic.app'; assert not app.exists()
shutil.copytree(ROOT/'build/BalloonSpace-2.1.0.app',app)
shutil.copyfile(bin_path/'BalloonSpace',app/'Contents/MacOS/BalloonSpace')
shutil.copyfile(bin_path/'balloonctl',app/'Contents/MacOS/balloonctl')
(app/'Contents/Resources/BuildInfo.txt').write_text('revision=859bb58-statusbar-diagnostic\nconfiguration=debug\nbuild_jobs=4\n')
subprocess.run(['codesign','--force','--deep','--sign','-','--identifier','dev.kion.balloonspace','--requirements','=designated => identifier "dev.kion.balloonspace"',str(app)],check=True,capture_output=True)
assert all(hashlib.sha256((SOURCE/p).read_bytes()).hexdigest()==v for p,v in MANIFEST['source_sha256'].items())
report.update(status='isolated-debug-diagnostic-built',finished_at_utc=datetime.now(timezone.utc).isoformat(),app_path=str(app),executable_sha256=hashlib.sha256((app/'Contents/MacOS/BalloonSpace').read_bytes()).hexdigest())
(HERE/'diagnostic-build-execution.json').write_text(json.dumps(report,indent=2)+'\n'); print(json.dumps(report),flush=True)
