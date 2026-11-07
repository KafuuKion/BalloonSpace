import Foundation
import Darwin
import MachO
@testable import BalloonCore
func emit(_ row:[String:Any])throws {print(String(data:try JSONSerialization.data(withJSONObject:row,options:[.sortedKeys]),encoding:.utf8)!);fflush(stdout)}
struct ProbeError:Error {let reason:String}
func bits(_ p:[Vector2])->[UInt64] {p.flatMap{[$0.x.bitPattern,$0.y.bitPattern]}}
do {
 let env=ProcessInfo.processInfo.environment
 setenv("BALLOON_R141_REFERENCE_DOMAIN_SEPARATION","1",1);setenv("BALLOON_R141_CAPTURE_CONTACT_SYSTEM","0",1)
 let resources=URL(fileURLWithPath:env["CAP_RESOURCES"]!)
 let recipe=try LocalNeckMaterialRecipe.prepare(indexData:Data(contentsOf:resources.appendingPathComponent("NC7/accepted-index.json")),resourceData:Data(contentsOf:resources.appendingPathComponent("NC7/assets/notes.nc7geometry.json")),family:"notes",policy:.notesCurrent1xSingleBodyV1)
 var settings=PhysicsSettings();settings.gravity=0
 let world=PhysicsWorld.makeSharedWetReferenceFuture(settings:settings,rng:RandomSource(seed:917),birthMaterialPolicies:[.notes:.authenticatedLocalNeck(recipe)],selectedEmptyExperimentPolicy:.completionInstantaneous,selectedPresetInflationExperimentPolicy:.quinticCompensatedFromEmpty)
 let obstacle=ObstacleSnapshot(timestamp:0,displays:[.init(id:1,frame:.init(x:0,y:0,width:4,height:4))],windows:[])
 let frame=try world.restoreOwnedCheckpoint(Data(contentsOf:URL(fileURLWithPath:env["CAP_CHECKPOINT"]!)),obstacles:obstacle,assets:[recipe.sourceBoundAsset])
 let bodies=frame.metadata.balloons.map{world.body(of:$0.id)!}
 let before=bodies.map{bits($0.positions)+bits($0.previousPositions)+bits($0.velocities)+$0.masses.map(\.bitPattern)}
 let d=bodies[1].solverCentroid-bodies[0].solverCentroid,n=d*(1/d.length)
 let wi=bodies.map{1/$0.solverTotalMass},sum=wi.reduce(0,+)
 for (i,b) in bodies.enumerated() {
  let t=n*(PhysicsWorld.deepOverlapStep*wi[i]/sum*(i==0 ? -1:1)),q=b.positions
  func rejects(_ t:Vector2)->[[String:Any]] {
   let candidate=q.map{$0+t}
   return q.indices.compactMap { k in
    let check=b.restorationCapCheck(k,entry:q,anchor:q,candidate:candidate,primaryVertices:[])
    return check.accepted ? nil:check.diagnostic
   }
  }
  let gx=q.reduce(0.0){max($0,max($1.x.ulp,($1.x+t.x).ulp))},gy=q.reduce(0.0){max($0,max($1.y.ulp,($1.y+t.y).ulp))}
  var choices:[[String:Any]]=[]
  for x in [(t.x/gx).rounded(.down)*gx,(t.x/gx).rounded(.up)*gx] {
   for y in [(t.y/gy).rounded(.down)*gy,(t.y/gy).rounded(.up)*gy] {
    let s=Vector2(x:x,y:y),bad=rejects(s)
    choices.append(["translation":[x,y],"notLonger":s.length<=t.length,"rejections":bad])
   }
  }
  try emit(["kind":"cap-values","bodyID":frame.metadata.balloons[i].id,"lambdaMax":b.law.lambdaMax,"requested":[t.x,t.y],"rawRejections":rejects(t),"grid":[gx,gy],"choices":choices])
 }
 guard bodies.map({bits($0.positions)+bits($0.previousPositions)+bits($0.velocities)+$0.masses.map(\.bitPattern)})==before else {throw ProbeError(reason:"value audit mutated body")}
 let paths=(0..<_dyld_image_count()).compactMap {i->String? in guard let n=_dyld_get_image_name(i) else{return nil};let p=String(cString:n);return URL(fileURLWithPath:p).lastPathComponent=="libBalloonCore.dylib" ? URL(fileURLWithPath:p).resolvingSymlinksInPath().path:nil}
 guard paths==[env["CAP_CORE_EXPECTED"]!] else {throw ProbeError(reason:"native image")}
 try emit(["kind":"result","status":"NATIVE_CAP_VALUE_AUDIT_PASS","WorldPositiveFrames":0,"bodyBitsUnchanged":true,"corePaths":paths])
} catch {try? emit(["kind":"failure","error":String(describing:error)]);exit(1)}
