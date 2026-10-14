"""Retain 305 successful parallel results; rebuild one corrected fixture and run missing serial gates."""
from pathlib import Path
import sys,hashlib,json,os,subprocess,xml.etree.ElementTree as ET
HERE=Path(__file__).resolve().parent;OLD=HERE.parent/'rope-and-settings-entry-regression-2026-10-01'
sys.path.insert(0,str(OLD));import root_run_features as r
r.SERIAL += ['ConnectionFollowupInteractionTests','EDRLayerContractTests','EDRHighlightTests','EDRMSAACoverageTests','OverlayEditorTests','PatternCanvasPreviewTests','PatternRenderPreviewTests','OverlayCanvasRealPreviewTests']
r.NEW_FILES += ['Tests/BalloonCoreTests/ConnectionReconnectCommandTests.swift','Tests/BalloonWorld2Tests/ConnectionReconnectTests.swift','Tests/BalloonSpaceTests/ConnectionReconnectPersistenceTests.swift','Tests/BalloonSpaceTests/ConnectionFollowupInteractionTests.swift','Tests/BalloonSpaceTests/EDRLayerContractTests.swift']
prior=HERE/'runs/integrated-fixture-correction';dest=HERE/'runs/remaining-after-external-frame-correction'
assert not dest.exists();dest.mkdir()
frozen=r.inputs();old=json.loads((prior/'source-hashes-after.json').read_text())
changed=[p for p in frozen if frozen[p]!=old.get(p)];assert changed==['Tests/BalloonWorld2Tests/ConnectionReconnectTests.swift'],changed
head=subprocess.check_output(['git','rev-parse','HEAD'],cwd=r.ROOT,text=True).strip()
required=r.feature_methods(r.ROOT,r.NEW_FILES);observed=set();prior_bad=[]
for case in ET.parse(prior/'parallel.xml').getroot().iter('testcase'):
 ident=(case.get('classname').rsplit('.',1)[-1],case.get('name'))
 if any(c.tag in ['failure','error','skipped'] for c in case):prior_bad.append(ident)
 else:observed.add(ident)
assert len(observed)==305 and prior_bad==[('ConnectionReconnectTests','testWorldReplacementRecordsEnergyClearsOnlyTargetCacheAndPreservesCopiedWorld')]
env=os.environ.copy()
for k in list(env):
 if k.startswith(('BALLOON_','WORLD2_','G_PRODUCT_')):env.pop(k)
env['VECLIB_MAXIMUM_THREADS']='1'
report={'status':'running','started_at':r.stamp(),'head':head,'input_count':len(frozen),'prior_passed_parallel_methods':305,'changed_inputs_since_prior':changed,'required_feature_methods':len(required),'performance_tasks':False,'runner_sha256':r.sha(Path(__file__)),'stages':{}}
r.save(dest/'source-hashes-before.json',frozen);r.save(dest/'execution.json',report)
base=['swift','test','--disable-sandbox','-c','release','--skip-build','-Xswiftc','-enable-testing']
stages=[('build',['swift','build','--disable-sandbox','-c','release','--build-tests','--jobs','4','-Xswiftc','-enable-testing'],600,None),('corrected-target',base+['--filter','ConnectionReconnectTests/testWorldReplacementRecordsEnergyClearsOnlyTargetCacheAndPreservesCopiedWorld','--xunit-output',str(dest/'corrected-target.xml')],90,['ConnectionReconnectTests']),('serial',base+['--filter','(^|\\.)('+'|'.join(r.SERIAL)+')/','--xunit-output',str(dest/'serial.xml')],600,r.SERIAL)]
try:
 for label,command,timeout,suites in stages:
  assert r.inputs()==frozen;print('START '+label,flush=True)
  result=r.run(command,env,dest/(label+'.log'),timeout);report['stages'][label]=result;r.save(dest/'execution.json',report)
  assert result['exit_code']==0 and not result.get('timed_out'),label+' failed'
  if suites:
   xml=dest/(label+'.xml')
   if not xml.exists():r.write_xunit(dest/(label+'.log'),xml)
   result['xunit']=r.parse_xml(xml,suites);assert not result['xunit']['failures_or_errors']
   observed.update((c.rsplit('.',1)[-1],n) for c,n in result['xunit']['identifiers'])
   assert not required & {(c['classname'].rsplit('.',1)[-1],c['name']) for c in result['xunit']['skipped']}
   print('DONE '+label+' '+str(result['xunit']['passed'])+' passed',flush=True)
  r.save(dest/'execution.json',report);assert r.inputs()==frozen
 assert required<=observed,sorted(required-observed)
 assert subprocess.check_output(['git','rev-parse','HEAD'],cwd=r.ROOT,text=True).strip()==head
 report.update(status='functional-regression-passed-only',required_feature_methods_observed=len(required),combined_successful_parallel_methods=306)
except BaseException as e:report.update(status='failed',failure=repr(e));raise
finally:
 final=r.inputs();r.save(dest/'source-hashes-after.json',final);report.update(finished_at=r.stamp(),inputs_unchanged=final==frozen);r.save(dest/'execution.json',report)
