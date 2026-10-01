from pathlib import Path
import sys,json,subprocess,os
HERE=Path(__file__).resolve().parent
sys.path.insert(0,str(HERE))
import root_run_features as helper
ROOT=helper.ROOT
previous=HERE/'runs/integrated-lifecycle-correction'
old=json.loads((previous/'execution.json').read_text())
assert old['stages']['parallel']['exit_code']==0
assert old['stages']['parallel']['xunit']['passed']==297
prior=json.loads((previous/'source-hashes-after.json').read_text())
frozen=helper.inputs()
assert set(prior)==set(frozen)
assert [p for p in frozen if frozen[p]!=prior[p]]==['Tests/BalloonSpaceTests/ContextMenuTests.swift']
assert not subprocess.run(['pgrep','-x','BalloonSpace'],capture_output=True).stdout
run=HERE/'runs/serial-menu-title-correction'; run.mkdir()
head=subprocess.check_output(['git','rev-parse','HEAD'],text=True,cwd=ROOT).strip()
report={'status':'running','started_at':helper.stamp(),'head':head,'runner_sha256':helper.sha(Path(__file__)),'production_source_identical_to_passed_parallel_run':True,'only_changed_input':'Tests/BalloonSpaceTests/ContextMenuTests.swift','stages':{}}
helper.save(run/'execution.json',report); helper.save(run/'source-hashes-before.json',frozen)
env=os.environ.copy()
for key in list(env):
 if key.startswith(('BALLOON_','WORLD2_','G_PRODUCT_')):env.pop(key)
env['VECLIB_MAXIMUM_THREADS']='1'
try:
 stages=[('build',['swift','build','--disable-sandbox','-c','release','--build-tests','--jobs','4','-Xswiftc','-enable-testing'],600),('serial',['swift','test','--disable-sandbox','-c','release','--skip-build','-Xswiftc','-enable-testing','--filter','(^|\\.)('+'|'.join(helper.SERIAL)+')/','--xunit-output',str(run/'serial.xml')],240)]
 for name,command,deadline in stages:
  print('START '+name,flush=True)
  result=helper.run(command,env,run/(name+'.log'),deadline); report['stages'][name]=result; helper.save(run/'execution.json',report)
  assert result['exit_code']==0 and not result.get('timed_out'),name
  assert helper.inputs()==frozen
  if name=='serial':
   xml=run/'serial.xml'
   if not xml.exists():helper.write_xunit(run/'serial.log',xml);result['xunit_origin']='derived-from-serial-xctest-log'
   else:result['xunit_origin']='swiftpm'
   result['xunit']=helper.parse_xml(xml,helper.SERIAL)
   assert not result['xunit']['failures_or_errors']
  print('DONE '+name,flush=True)
  helper.save(run/'execution.json',report)
 parallel=old['stages']['parallel']['xunit']; serial=report['stages']['serial']['xunit']
 required=helper.feature_methods(ROOT,helper.NEW_FILES)
 observed={(c.rsplit('.',1)[-1],n) for c,n in parallel['identifiers']+serial['identifiers']}
 skipped={(p['classname'].rsplit('.',1)[-1],p['name']) for p in parallel['skipped']+serial['skipped']}
 assert required<=observed and not required&skipped
 assert subprocess.check_output(['git','rev-parse','HEAD'],text=True,cwd=ROOT).strip()==head
 report.update(status='functional-regression-passed-only',tests=parallel['tests']+serial['tests'],passed=parallel['passed']+serial['passed'],skipped=len(skipped),failed=0,required_methods_passed=len(required),parallel_source_record=str(previous/'execution.json'),parallel_xml_sha256=helper.sha(previous/'parallel.xml'),parallel_log_sha256=helper.sha(previous/'parallel.log'))
except BaseException as error:
 report.update(status='failed',failure=str(error));raise
finally:
 final=helper.inputs();helper.save(run/'source-hashes-after.json',final);report.update(finished_at=helper.stamp(),inputs_unchanged=final==frozen);helper.save(run/'execution.json',report);print(json.dumps(report,ensure_ascii=False),flush=True)
