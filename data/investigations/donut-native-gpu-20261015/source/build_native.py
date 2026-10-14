#!/usr/bin/env python3
from pathlib import Path
import subprocess,json,time,os,hashlib,platform
R=Path(__file__).resolve().parents[1]; H=R/'inputs/extracted/donut-full1920-next-gates-r1/handoff-payload'; B=R/'build'; N=B/'native'
def readcmd(a): return subprocess.check_output(a,text=True).strip()
swift=readcmd(['xcrun','--find','swiftc']); sdk=readcmd(['xcrun','--sdk','macosx','--show-sdk-path']); triple=platform.machine()+'-apple-macosx14.0'
env=dict(os.environ,TMPDIR=str(R/'build/tmp'),CLANG_MODULE_CACHE_PATH=str(N/'module-cache'),SWIFT_MODULECACHE_PATH=str(N/'module-cache'))
Path(env['TMPDIR']).mkdir(exist_ok=True)
def run(name,cmd,timeout):
 t=time.monotonic(); receipt={'command':cmd,'timeoutSeconds':timeout,'utc':readcmd(['date','-u','+%Y-%m-%dT%H:%M:%SZ'])}
 with (R/f'receipts/{name}.log').open('wb') as f:
  try: result=subprocess.run(cmd,stdout=f,stderr=subprocess.STDOUT,timeout=timeout,env=env); receipt['exitCode']=result.returncode
  except subprocess.TimeoutExpired: receipt['timedOut']=True; receipt['exitCode']=-1
 receipt['wallSeconds']=time.monotonic()-t
 (R/f'receipts/{name}.json').write_text(json.dumps(receipt,indent=2)+'\n'); print(name,receipt['exitCode'],round(receipt['wallSeconds'],3),flush=True)
 if receipt['exitCode']: raise SystemExit(receipt['exitCode'])
(R/'receipts/toolchain.json').write_text(json.dumps({'swiftc':swift,'swiftVersion':readcmd([swift,'--version']),'sdk':sdk,'sdkVersion':readcmd(['xcrun','--sdk','macosx','--show-sdk-version']),'triple':triple,'minimumSource':'canonical Package.swift .macOS(.v14)','os':readcmd(['sw_vers']),'CryptoKitMapping':'Apple SDK; Linux Crypto/BoringSSL include/object/link entries absent; original source/compile defines unchanged'},indent=2)+'\n')
run('crypto-compile',[swift,'-sdk',sdk,'-target',triple,'-module-cache-path',str(N/'module-cache'),str(R/'source/crypto-smoke.swift'),'-o',str(N/'crypto-smoke')],300)
run('crypto-run',[str(N/'crypto-smoke')],30)
lists=json.loads((H/'SOURCE-LISTS.json').read_text())
for key,out in [('core','Core'),('appCPU','AppCPU')]: (B/f'{out}.SwiftFileList').write_text('\n'.join(str(H/x) for x in lists[key])+'\n')
for key,name in [('core','core'),('appCPU','appCPU')]:
 cmd=json.loads((H/f'NATIVE-{name}-COMMAND-TEMPLATE.json').read_text())
 replacements={'$SWIFTC':swift,'$SDKROOT':sdk,'$TARGET_TRIPLE':triple,'$TASK_ROOT':str(R)}
 for i,v in enumerate(cmd):
  for a,b in replacements.items(): v=v.replace(a,b)
  cmd[i]=v
 run('compile-'+key,cmd,900 if key=='core' else 300)
