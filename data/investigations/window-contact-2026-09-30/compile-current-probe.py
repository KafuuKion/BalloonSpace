#!/usr/bin/env python3
import datetime, hashlib, json, subprocess
from pathlib import Path
HERE=Path(__file__).resolve().parent
ROOT=HERE.parents[2]
OUT=HERE/'current-release-2026-09-30'; OUT.mkdir(exist_ok=True)
BUILD=ROOT/'.build/arm64-apple-macosx/release'
objects=sorted((BUILD/'BalloonCore.build').glob('*.o'))+sorted((BUILD/'BalloonWorld2.build').glob('*.o'))
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
utc=lambda:datetime.datetime.now(datetime.timezone.utc).isoformat()
command=['swiftc','-O','-parse-as-library','-module-cache-path','/tmp/window-contact-current-modules-20260930','-I',str(BUILD/'Modules'),str(HERE/'WindowContactProbe.swift')]+[str(p) for p in objects]+['-framework','Accelerate','-o','/tmp/window-contact-probe-current-20260930']
(OUT/'source-dirty.diff').write_bytes(subprocess.check_output(['git','diff','--','Sources/BalloonCore','Sources/BalloonWorld2']))
metadata={'label':'current dirty Release enableTesting objects, not exact 955 baseline','revision':subprocess.check_output(['git','rev-parse','HEAD'],text=True).strip(),'startedUTC':utc(),'command':command,'probeSHA256':sha(HERE/'WindowContactProbe.swift'),'objects':[{'path':str(p.relative_to(ROOT)),'SHA256':sha(p),'mtime':p.stat().st_mtime} for p in objects]}
result=subprocess.run(command,stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True)
(OUT/'compile.log').write_text(result.stdout)
metadata.update(finishedUTC=utc(),returnCode=result.returncode)
(OUT/'build.json').write_text(json.dumps(metadata,indent=2)+'\n')
print(json.dumps({k:v for k,v in metadata.items() if k not in ('objects','command')},indent=2)); print(result.stdout,end='')
raise SystemExit(result.returncode)
