from pathlib import Path
import hashlib,json,subprocess,datetime
root=Path(__file__).resolve().parents[4]
out=root/'data/investigations/d1-window-edge-product-2026-10-01'
files=[
 'Sources/BalloonCore/WindowEdgeAnchor.swift','Sources/BalloonCore/WorldCommand.swift','Sources/BalloonCore/WorldSnapshot.swift',
 'Sources/BalloonCore/Attachments.swift','Sources/BalloonCore/PhysicsWorld.swift','Sources/BalloonWorld2/World.swift',
 'Sources/BalloonWorld2/World2FixedScene.swift','Sources/BalloonWorld2/WorldProductReadings.swift','Sources/BalloonSpace/WorldPersistence.swift',
 'Tests/BalloonCoreTests/WindowEdgeAnchorTests.swift','Tests/BalloonWorld2Tests/WindowEdgeConnectionTests.swift','Tests/BalloonSpaceTests/WindowEdgePersistenceTests.swift']
manifest={'captured_at':datetime.datetime.now().astimezone().isoformat(),'swift_build':'not_run','swift_tests':'not_run','app_launch':'not_run',
 'files':[{ 'path':p,'sha256':hashlib.sha256((root/p).read_bytes()).hexdigest()} for p in files]}
patch=subprocess.run(['git','diff','--',*files],cwd=root,text=True,capture_output=True,check=True).stdout
for p in files:
 tracked=subprocess.run(['git','ls-files','--error-unmatch',p],cwd=root,capture_output=True)
 if tracked.returncode:
  addition=subprocess.run(['git','diff','--no-index','--','/dev/null',p],cwd=root,text=True,capture_output=True)
  assert addition.returncode==1
  patch+=addition.stdout
(out/'source-change.patch').write_text(patch)
check=subprocess.run(['git','diff','--check','--',*files],cwd=root,text=True,capture_output=True)
manifest['git_diff_check']={'exit_code':check.returncode,'stdout':check.stdout,'stderr':check.stderr}
(out/'source-hashes.json').write_text(json.dumps(manifest,indent=2)+'\n')
print(json.dumps({'files':len(files),'git_diff_check_exit_code':check.returncode,'swift_tests':'not_run'}))
