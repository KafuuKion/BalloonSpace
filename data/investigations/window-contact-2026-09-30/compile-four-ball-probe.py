#!/usr/bin/env python3
"""Compile only the data harness against the current production Release objects.
No compilation occurs until this script is explicitly executed in a reserved slot.
"""
import datetime,hashlib,json,subprocess,sys
from pathlib import Path
HERE=Path(__file__).resolve().parent; ROOT=HERE.parents[2]
if len(sys.argv) not in (2,3): raise SystemExit('usage: compile-four-ball-probe.py UNIQUE_LABEL [EXISTING_BUILD_MANIFEST]')
label=sys.argv[1]
if not label.replace('-','').replace('_','').isalnum(): raise SystemExit('invalid label')
OUT=HERE/'four-ball-collision'/label
if OUT.exists(): raise SystemExit(f'evidence directory already exists: {OUT}; choose a new label')
BUILD=ROOT/'.build/arm64-apple-macosx/release'
binary=Path('/tmp')/f'four-ball-collision-probe-20260930-{label}'
if binary.exists(): raise SystemExit(f'binary already exists: {binary}; choose a new label')
objects=sorted((BUILD/'BalloonCore.build').glob('*.o'))+sorted((BUILD/'BalloonWorld2.build').glob('*.o'))
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
utc=lambda:datetime.datetime.now(datetime.timezone.utc).isoformat()
modules=sorted((BUILD/'Modules').glob('BalloonCore.*'))+sorted((BUILD/'Modules').glob('BalloonWorld2.*'))
object_readings=[{'path':str(p.relative_to(ROOT)),'SHA256':sha(p)} for p in objects]
module_readings=[{'path':str(p.relative_to(ROOT)),'SHA256':sha(p)} for p in modules]
existing_manifest=Path(sys.argv[2]).resolve() if len(sys.argv)==3 else None
baseline=None
if existing_manifest:
 baseline=json.loads(existing_manifest.read_text())
 if baseline.get('returnCode') != 0: raise SystemExit('existing manifest compilation failed')
 for key,current in [('objects',object_readings),('modules',module_readings)]:
  expected={x['path']:x['SHA256'] for x in baseline[key]}; actual={x['path']:x['SHA256'] for x in current}
  if expected != actual: raise SystemExit(f'{key} SHA manifest mismatch; no compilation performed')
OUT.mkdir(parents=True,exist_ok=False)
(OUT/'FourBallCollisionProbe.swift').write_bytes((HERE/'FourBallCollisionProbe.swift').read_bytes())
command=['swiftc','-O','-parse-as-library','-module-cache-path',f'/tmp/four-ball-collision-modules-20260930-{label}','-I',str(BUILD/'Modules'),str(OUT/'FourBallCollisionProbe.swift')]+[str(p) for p in objects]+['-framework','Accelerate','-o',str(binary)]
(OUT/'source-dirty.diff').write_bytes(subprocess.check_output(['git','diff','--','Sources/BalloonCore','Sources/BalloonWorld2']))
metadata={'scope':'Synthetic four real mesh bodies with normal facade gestures; not native state replay','startedUTC':utc(),'label':label,'revision':subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),'command':command,'binary':str(binary),'probeSHA256':sha(OUT/'FourBallCollisionProbe.swift'),'objects':object_readings,'modules':module_readings}
metadata.update(compiledProductionRevision=baseline['revision'] if baseline else None,
 pendingDirtySourceNotInObjects=True if baseline else None,
 compiledSourceProvenance='Exact object/module SHA equality with existing successful build manifest' if baseline else 'Object/module hashes only; source revision not inferred',
 existingManifest=str(existing_manifest) if existing_manifest else None,
 existingManifestSHA256=sha(existing_manifest) if existing_manifest else None,
 sourceDirtyDiffScope='Current working tree only; NOT executed production source when linking preserved objects')
if baseline: (OUT/'existing-production-build.json').write_bytes(existing_manifest.read_bytes())
result=subprocess.run(command,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
(OUT/'compile.log').write_text(result.stdout); metadata.update(finishedUTC=utc(),returnCode=result.returncode)
if result.returncode == 0: metadata['binarySHA256']=sha(binary)
(OUT/'build.json').write_text(json.dumps(metadata,indent=2)+'\n')
print(json.dumps({k:v for k,v in metadata.items() if k not in ('objects','modules','command')},indent=2)); print(result.stdout,end='')
raise SystemExit(result.returncode)
