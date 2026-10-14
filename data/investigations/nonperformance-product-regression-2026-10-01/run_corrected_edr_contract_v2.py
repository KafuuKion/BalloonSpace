"""Correct a native-default fixture assumption; preserve all other successful results."""
from pathlib import Path
import sys,json,os,subprocess,xml.etree.ElementTree as ET
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/'rope-and-settings-entry-regression-2026-10-01'))
import root_run_features as r
from xctest_log_current import write_xunit
r.NEW_FILES += ['Tests/BalloonCoreTests/ConnectionReconnectCommandTests.swift','Tests/BalloonWorld2Tests/ConnectionReconnectTests.swift','Tests/BalloonSpaceTests/ConnectionReconnectPersistenceTests.swift','Tests/BalloonSpaceTests/ConnectionFollowupInteractionTests.swift','Tests/BalloonSpaceTests/EDRLayerContractTests.swift']
prior=HERE/'runs/final-serial';dest=HERE/'runs/edr-native-default-correction-v2'
assert not dest.exists();dest.mkdir()
frozen=r.inputs();old=json.loads((prior/'source-hashes-after.json').read_text())
assert [p for p in frozen if frozen[p]!=old.get(p)]==['Tests/BalloonSpaceTests/EDRLayerContractTests.swift']
write_xunit(prior/'serial.log',dest/'prior-serial-derived.xml')
observed=set();skipped=[];failures=[]
for path in [HERE/'runs/integrated-fixture-correction/parallel.xml',prior/'corrected-target-derived.xml',dest/'prior-serial-derived.xml']:
    for c in ET.parse(path).getroot().iter('testcase'):
        identity=(c.get('classname').rsplit('.',1)[-1],c.get('name'))
        if c.find('skipped') is not None:skipped.append(identity)
        elif c.find('failure') is not None or c.find('error') is not None:failures.append(identity)
        else:observed.add(identity)
assert len(observed)==465
assert failures==[('ConnectionReconnectTests','testWorldReplacementRecordsEnergyClearsOnlyTargetCacheAndPreservesCopiedWorld'),('EDRLayerContractTests','testEDRConfigurationPreservesSDRLayerFactoryContract')]
assert skipped==[('VerticalDualDisplayTests','testWindowInitInterpretsContentRectInScreenSpace')]
required=r.feature_methods(r.ROOT,r.NEW_FILES)
head=subprocess.check_output(['git','rev-parse','HEAD'],cwd=r.ROOT,text=True).strip()
assert head==json.loads((prior/'execution.json').read_text())['head']
env=os.environ.copy()
for k in list(env):
    if k.startswith(('BALLOON_','WORLD2_','G_PRODUCT_')):env.pop(k)
env['VECLIB_MAXIMUM_THREADS']='1'
report={'status':'running','started_at':r.stamp(),'head':head,'input_count':len(frozen),'retained_successful_methods':465,'retained_skipped':skipped,'required_feature_methods':len(required),'performance_tasks':False,'runner_sha256':r.sha(Path(__file__)),'stages':{}}
r.save(dest/'source-hashes-before.json',frozen);r.save(dest/'execution.json',report)
try:
    base=['swift','test','--disable-sandbox','-c','release','--skip-build','-Xswiftc','-enable-testing']
    stages=[('build',['swift','build','--disable-sandbox','-c','release','--build-tests','--jobs','4','-Xswiftc','-enable-testing'],600),('target',base+['--filter','EDRLayerContractTests/testEDRConfigurationPreservesSDRLayerFactoryContract','--xunit-output',str(dest/'target.xml')],90)]
    for label,command,timeout in stages:
        assert r.inputs()==frozen;print('START '+label,flush=True)
        result=r.run(command,env,dest/(label+'.log'),timeout);report['stages'][label]=result;r.save(dest/'execution.json',report)
        assert result['exit_code']==0 and not result.get('timed_out'),label+' failed'
        if label=='target':
            if not (dest/'target.xml').exists():write_xunit(dest/'target.log',dest/'target.xml')
            result['xunit']=r.parse_xml(dest/'target.xml',['EDRLayerContractTests'])
            assert result['xunit']['passed']==1 and not result['xunit']['failures_or_errors']
            observed.update((c.rsplit('.',1)[-1],n) for c,n in result['xunit']['identifiers'])
        r.save(dest/'execution.json',report)
    assert required<=observed,sorted(required-observed)
    assert r.inputs()==frozen
    assert subprocess.check_output(['git','rev-parse','HEAD'],cwd=r.ROOT,text=True).strip()==head
    report.update(status='functional-regression-passed-only',required_feature_methods_observed=len(required),passed=len(observed),skipped=len(skipped),failure_count=0)
except BaseException as e:report.update(status='failed',failure=repr(e));raise
finally:
    final=r.inputs();r.save(dest/'source-hashes-after.json',final);report.update(finished_at=r.stamp(),inputs_unchanged=final==frozen);r.save(dest/'execution.json',report)
    print(json.dumps(report,ensure_ascii=False),flush=True)
