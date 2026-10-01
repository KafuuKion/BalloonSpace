"""Reuse completed passes, derive the singular-test log, run only unexecuted serial gates."""
from pathlib import Path
import sys, json, os, subprocess, xml.etree.ElementTree as ET
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/'rope-and-settings-entry-regression-2026-10-01'))
import root_run_features as r
from xctest_log_current import write_xunit
r.SERIAL += ['ConnectionFollowupInteractionTests','EDRLayerContractTests','EDRHighlightTests','EDRMSAACoverageTests','OverlayEditorTests','PatternCanvasPreviewTests','PatternRenderPreviewTests','OverlayCanvasRealPreviewTests']
r.NEW_FILES += ['Tests/BalloonCoreTests/ConnectionReconnectCommandTests.swift','Tests/BalloonWorld2Tests/ConnectionReconnectTests.swift','Tests/BalloonSpaceTests/ConnectionReconnectPersistenceTests.swift','Tests/BalloonSpaceTests/ConnectionFollowupInteractionTests.swift','Tests/BalloonSpaceTests/EDRLayerContractTests.swift']
prior=HERE/'runs/integrated-fixture-correction'
corrected=HERE/'runs/remaining-after-external-frame-correction'
dest=HERE/'runs/final-serial'
assert not dest.exists();dest.mkdir()
frozen=r.inputs();assert frozen==json.loads((corrected/'source-hashes-after.json').read_text())
previous=json.loads((corrected/'execution.json').read_text())
assert previous['inputs_unchanged'] and all(previous['stages'][s]['exit_code']==0 for s in ['build','corrected-target'])
assert previous['stages']['corrected-target']['log_sha256']==r.sha(corrected/'corrected-target.log')
write_xunit(corrected/'corrected-target.log',dest/'corrected-target-derived.xml')
target=r.parse_xml(dest/'corrected-target-derived.xml',['ConnectionReconnectTests'])
assert target['passed']==1 and not target['failures_or_errors']
observed={(c.rsplit('.',1)[-1],n) for c,n in target['identifiers']}
for case in ET.parse(prior/'parallel.xml').getroot().iter('testcase'):
    if not any(c.tag in ['failure','error','skipped'] for c in case):observed.add((case.get('classname').rsplit('.',1)[-1],case.get('name')))
assert len(observed)==306
required=r.feature_methods(r.ROOT,r.NEW_FILES)
head=subprocess.check_output(['git','rev-parse','HEAD'],cwd=r.ROOT,text=True).strip();assert head==previous['head']
env=os.environ.copy()
for k in list(env):
    if k.startswith(('BALLOON_','WORLD2_','G_PRODUCT_')):env.pop(k)
env['VECLIB_MAXIMUM_THREADS']='1'
report={'status':'running','started_at':r.stamp(),'head':head,'input_count':len(frozen),'parallel_passed':306,'required_feature_methods':len(required),'performance_tasks':False,'runner_sha256':r.sha(Path(__file__)),'parser_sha256':r.sha(HERE/'xctest_log_current.py'),'reused_corrected_target':target}
r.save(dest/'source-hashes-before.json',frozen);r.save(dest/'execution.json',report)
try:
    print('START serial',flush=True)
    command=['swift','test','--disable-sandbox','-c','release','--skip-build','-Xswiftc','-enable-testing','--filter','(^|\\.)('+'|'.join(r.SERIAL)+')/','--xunit-output',str(dest/'serial.xml')]
    result=r.run(command,env,dest/'serial.log',600);report['serial']=result;r.save(dest/'execution.json',report)
    assert result['exit_code']==0 and not result.get('timed_out'),'Serial stage failed'
    xml=dest/'serial.xml'
    if not xml.exists():write_xunit(dest/'serial.log',xml)
    result['xunit']=r.parse_xml(xml,r.SERIAL);assert not result['xunit']['failures_or_errors']
    observed.update((c.rsplit('.',1)[-1],n) for c,n in result['xunit']['identifiers'])
    assert not required & {(c['classname'].rsplit('.',1)[-1],c['name']) for c in result['xunit']['skipped']}
    assert required<=observed,sorted(required-observed)
    assert subprocess.check_output(['git','rev-parse','HEAD'],cwd=r.ROOT,text=True).strip()==head
    report.update(status='functional-regression-passed-only',required_feature_methods_observed=len(required),passed=306+result['xunit']['passed'],skipped=len(result['xunit']['skipped']))
except BaseException as e:report.update(status='failed',failure=repr(e));raise
finally:
    final=r.inputs();r.save(dest/'source-hashes-after.json',final);report.update(finished_at=r.stamp(),inputs_unchanged=final==frozen);r.save(dest/'execution.json',report)
    print(json.dumps(report,ensure_ascii=False),flush=True)
