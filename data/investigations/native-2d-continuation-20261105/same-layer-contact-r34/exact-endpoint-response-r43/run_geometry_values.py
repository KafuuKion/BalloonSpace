"""Source-bound pure old/new repair on the actual R42 endpoint, no World."""
from pathlib import Path
import fcntl,hashlib,json,os,subprocess,sys
sys.dont_write_bytecode=True
H=Path(__file__).resolve().parent;ROOT=next(p for p in H.parents if (p/'Package.swift').exists())
sys.path.insert(0,str(H.parent.parent/'archived-pending-r21'))
from bounded import run
def save(name,value):(H/name).write_text(json.dumps(value,indent=2)+'\n')
sha=lambda p:hashlib.sha256(p.read_bytes()).hexdigest()
assert not (H/'GEOMETRY-VALUES-RESULT.json').exists()
cache=ROOT/'data/build-cache/swiftpm/tasks/native-admissible-escape-r42-20261106'
native=cache/'candidate';inc=ROOT/'Sources/OrientationEnvironment/include'
swift=subprocess.check_output(['xcrun','--find','swiftc'],text=True).strip()
sdk=subprocess.check_output(['xcrun','--show-sdk-path'],text=True).strip()
prefix='''import Foundation
import Darwin
@testable import BalloonCore
final class RepairValues {
 let selfCCDStartPositions:[Vector2]
 let nextVertex:[Int]
 let prevVertex:[Int]
 let loopOfVertex:[Int]
 let currentNumericalEndpointWallPlanes:[(normal:Vector2,offset:Double)]=[]
 let mainCrossLoopContactEnabled=false
 var currentEndpointConflictScans=0
 var vertexCount:Int {nextVertex.count}
 var referenceEndpointContactTolerance:Double {OrientedBoundaryDomain.numericalSurfaceContactTolerance}
 var usesExactReferenceEndpointContacts:Bool {true}
 init(epoch:[Vector2],next:[Int]) {
  selfCCDStartPositions=epoch;nextVertex=next
  var previous=next;for i in next.indices {previous[next[i]]=i};prevVertex=previous
  loopOfVertex=Array(repeating:0,count:next.count)
 }
'''
lock=Path('/tmp/balloon-core-build.lock').open('a+');fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
results=[]
try:
 for label,source in [('old',H.parent/'admissible-escape-r42/candidate/SoftBalloon.swift'),('new',H/'candidate/SoftBalloon.swift')]:
  text=source.read_text();start=text.index('    private func referenceEndpointPairs(');end=text.index('    /// Window contact is a two-dimensional bend',start);pairs=text[start:end]
  start=text.index('    private func projectReferenceEndpointCrossings(')
  end=text.index('\n    private func ',start+16)
  # The following method documentation may remain as harmless trailing comments.
  repair=text[start:end]+'\n'
  assert 'return q\n    }' in repair and repair.count('private func ')==1
  invoke='try ' if label=='new' else ''
  wrapper=''' func run(_ q:[Vector2],domain:OrientedBoundaryDomain,repairs:inout [[String:Any]])throws->[Vector2] {
   try projectReferenceEndpointCrossings(q,domain:domain,repairs:&repairs)
 }
}
'''
  fragment=prefix+pairs+repair+wrapper+(H/'geometry_values_tail.swift').read_text()
  src=H/('geometry-values-'+label+'.swift');assert not src.exists();src.write_text(fragment)
  host=cache/('r43-geometry-values-'+label)
  argv=[swift,'-j','1','-O','-swift-version','5','-target','arm64-apple-macosx26.0','-sdk',sdk,'-I',str(native),'-I',str(inc),'-Xcc','-fmodule-map-file='+str(inc/'module.modulemap'),'-module-cache-path',str(cache/'module-cache'),'-L',str(native),'-lBalloonCore','-Xlinker','-rpath','-Xlinker',str(native),str(src),'-o',str(host)]
  env={'PATH':'/usr/bin:/bin:/usr/sbin:/sbin','TMPDIR':os.environ.get('TMPDIR','/tmp'),'GEOMETRY_WITNESS':str(H/'raw/endpoint-witness.json'),'GEOMETRY_VARIANT':label}
  save('GEOMETRY-'+label.upper()+'-PLAN.json',{'argv':argv,'environment':env,'actualSourceSHA256':sha(source),'fragmentSHA256':sha(src),'witnessSHA256':sha(H/'raw/endpoint-witness.json'),'Worlds':0,'physicalFrames':0,'qualification':'actual two source methods; harness supplies recorded epoch/topology, single dry loop eligibility and no nearby wall; native unchanged R42 math/domain'})
  output=H/'geometry-execution'/label
  compiled=run(output,'compile',argv,env,cwd=ROOT,seconds=120,limit=2**22)
  row={'label':label,'compile':compiled};results.append(row);save('GEOMETRY-VALUES-RESULT.json',{'status':'IN_PROGRESS','results':results});assert compiled['exitCode']==0
  row['run']=run(output,'run',[str(host)],env,cwd=ROOT,seconds=60,limit=2**22)
  row['rows']=[json.loads(s) for s in (output/'run.stdout').read_text().splitlines()]
  save('GEOMETRY-VALUES-RESULT.json',{'status':'RECORDED_REQUIRES_INDEPENDENT_GEOMETRY_AUDIT','results':results})
  assert row['run']['exitCode']==0
 print(json.dumps({'results':[{'label':r['label'],'runExit':r['run']['exitCode'],'maximumMovementM':r['rows'][0].get('maximumMovementM'),'repairs':len(r['rows'][0].get('repairs',[]))} for r in results]}))
finally:
 fcntl.flock(lock,fcntl.LOCK_UN);lock.close();save('GEOMETRY-LOCK-RELEASED.json',{'status':'RELEASED','newWorlds':0})
