import Foundation
import CryptoKit
import Darwin
import MachO
@testable import BalloonCore
struct Failure:Error {let reason:String}
func need(_ x:Bool,_ why:String)throws{if !x{throw Failure(reason:why)}}
func emit(_ row:[String:Any])throws{print(String(data:try JSONSerialization.data(withJSONObject:row,options:[.sortedKeys]),encoding:.utf8)!);fflush(stdout)}
struct CP:Decodable {struct Row:Decodable{let id:Int;let body:Data};let bodies:[Row]}
struct Physical:Decodable{let positions:[Vector2];let previous:[Vector2];let velocities:[Vector2];let masses:[Double]}
func bits(_ p:[Vector2])->[UInt64]{p.flatMap{[$0.x.bitPattern,$0.y.bitPattern]}}
let env=ProcessInfo.processInfo.environment,output=URL(fileURLWithPath:ProcessInfo.processInfo.environment["CONTACT_OUTPUT"]!)
try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
setenv("BALLOON_R141_REFERENCE_DOMAIN_SEPARATION","1",1);setenv("BALLOON_R141_CAPTURE_CONTACT_SYSTEM","1",1);setenv("BALLOON_R141_STAGE_GEOMETRY_DIAGNOSTICS","1",1);setenv("VECLIB_MAXIMUM_THREADS","1",1)
let resources=URL(fileURLWithPath:env["CONTACT_RESOURCES"]!)
let recipe=try LocalNeckMaterialRecipe.prepare(indexData:Data(contentsOf:resources.appendingPathComponent("NC7/accepted-index.json")),resourceData:Data(contentsOf:resources.appendingPathComponent("NC7/assets/notes.nc7geometry.json")),family:"notes",policy:.notesCurrent1xSingleBodyV1)
var settings=PhysicsSettings();settings.gravity=0
let obstacles=ObstacleSnapshot(timestamp:0,displays:[.init(id:1,frame:.init(x:0,y:0,width:4,height:4))],windows:[])
let world=PhysicsWorld.makeSharedWetReferenceFuture(settings:settings,rng:RandomSource(seed:917),birthMaterialPolicies:[.notes:.authenticatedLocalNeck(recipe)],selectedEmptyExperimentPolicy:.completionInstantaneous,selectedPresetInflationExperimentPolicy:.quinticCompensatedFromEmpty)
world.transactionalFrames=true
let checkpoint=try Data(contentsOf:URL(fileURLWithPath:env["CONTACT_CHECKPOINT"]!))
var frame=try world.restoreOwnedCheckpoint(checkpoint,obstacles:obstacles,assets:[recipe.sourceBoundAsset])
let expected=try JSONDecoder().decode(CP.self,from:checkpoint)
try need(frame.metadata.balloons.count==2,"restore two bodies")
for row in expected.bodies {
 guard let b=world.body(of:row.id) else{throw Failure(reason:"missing body")}
 let p=try JSONDecoder().decode(Physical.self,from:row.body)
 try need(bits(b.positions)==bits(p.positions) && bits(b.previousPositions)==bits(p.previous) && bits(b.velocities)==bits(p.velocities) && b.masses.map(\.bitPattern)==p.masses.map(\.bitPattern),"restored q/h/v/m must equal saved source bits")
 try need(b.runtimeBackend == .reference && b.useCurrentNumericalEndpoint && b.hasSelectedDryGasReference,"same actual numerical dry route")
}
try need(frame.metadata.balloons.allSatisfy{$0.layer == .behind && $0.layerIsExplicit && !$0.isGrabbed},"same released layer flags")
let initial=try world.captureOwnedCheckpoint();try initial.write(to:output.appendingPathComponent("initial-restored.checkpoint"),options:.withoutOverwriting)
func dataRow(_ frame:OwnedWorldFrame,_ index:Int)throws->[String:Any]{
 let bodies=try frame.metadata.balloons.map{r->[String:Any] in
  guard let b=world.body(of:r.id)else{throw Failure(reason:"missing body")}
  let q=b.solverPositions
  let area=b.worldRegionInputs.filter{!$0.isThroat}.reduce(0.0){$0+max(0,$1.area)}
  return ["id":r.id,"layer":r.layer.rawValue,"explicit":r.layerIsExplicit,"grabbed":r.isGrabbed,"pointBits":q.map{[$0.x.bitPattern,$0.y.bitPattern]},"historyBits":b.previousPositions.map{[$0.x.bitPattern,$0.y.bitPattern]},"velocityBits":b.velocities.map{[$0.x.bitPattern,$0.y.bitPattern]},"loops":b.loopRanges.map{[$0.start,$0.count]},"centroid":[b.solverCentroid.x,b.solverCentroid.y],"effectiveRadius":sqrt(area/Double.pi),"mass":b.solverTotalMass,"maxSpeed":b.maxSpeed()]
 }
 return ["kind":"state","newFrame":index,"tick":frame.metadata.tick,"simTime":frame.metadata.simTime,"bodies":bodies]
}
func overlap()throws->Bool{
 let ids=frame.metadata.balloons.map(\.id);let a=world.body(of:ids[0])!,b=world.body(of:ids[1])!,q=a.solverPositions,r=b.solverPositions
 for la in a.loopRanges {for i in la.start..<(la.start+la.count){let z=la.start+(i-la.start+1)%la.count
  for lb in b.loopRanges {for j in lb.start..<(lb.start+lb.count){let w=lb.start+(j-lb.start+1)%lb.count
   if (q[z]-q[i]).cross(r[j]-q[i])*(q[z]-q[i]).cross(r[w]-q[i])<0 && (r[w]-r[j]).cross(q[i]-r[j])*(r[w]-r[j]).cross(q[z]-r[j])<0{return true}
  }}
 }}
 func inside(_ p:Vector2,_ body:SoftBalloon)->Bool{let q=body.solverPositions;var hit=false
  for loop in body.loopRanges {var j=loop.start+loop.count-1
   for i in loop.start..<(loop.start+loop.count){let a=q[i],b=q[j];if (a.y>p.y) != (b.y>p.y) && p.x<(b.x-a.x)*(p.y-a.y)/(b.y-a.y)+a.x{hit.toggle()};j=i}
  };return hit
 }
 return q.contains{inside($0,b)} || r.contains{inside($0,a)}
}
var rows=0,status="BOUNDED_WINDOW_ENDED_STILL_OVERLAPPING",lastBefore=initial
try emit(["kind":"restoration","qhvMassBitsExact":true,"sourceTick":frame.metadata.tick,"sourceSimTime":frame.metadata.simTime,"deepRatio":PhysicsWorld.deepOverlapRatio,"deepStepM":PhysicsWorld.deepOverlapStep,"deepTotalStepM":PhysicsWorld.deepOverlapTotalStep,"frameLimit":1,"initialSourceNotReplayed":true])
try emit(dataRow(frame,0));try need(try overlap(),"source must still overlap")
for i in 1...1 {
 lastBefore=try world.captureOwnedCheckpoint()
 do {let next=try world.stepOwned(realElapsed:1.0/480,obstacles:obstacles,commands:[],substepsPerFrame:1)
  try need(next.metadata.simTime>frame.metadata.simTime,"no positive progress")
  frame=next;rows+=1;try emit(dataRow(frame,i))
  if try !overlap(){status="MATERIAL_OVERLAP_CLEARED";break}
 }catch{status="REJECTED";try emit(["kind":"rejection","newFrame":i,"error":String(describing:error)]);break}
}

ContactSolver.emitCapturedNumericalContactSystem()
let phases=Mirror(reflecting:world).children.first{$0.label=="r141ContactPhasePoses"}?.value as? [[String:Any]] ?? []
try emit(["kind":"phase-capture","rows":phases])
for row in frame.metadata.balloons {if let b=world.body(of:row.id){try emit(["kind":"prediction-accounting","id":row.id,"value":b.referencePredictionAccounting])}}
try lastBefore.write(to:output.appendingPathComponent("last-before.checkpoint"),options:.withoutOverwriting)
try world.captureOwnedCheckpoint().write(to:output.appendingPathComponent("terminal.checkpoint"),options:.withoutOverwriting)
let corePaths=(0..<_dyld_image_count()).compactMap{index->String? in guard let n=_dyld_get_image_name(index)else{return nil};let p=String(cString:n);return URL(fileURLWithPath:p).lastPathComponent=="libBalloonCore.dylib" ? URL(fileURLWithPath:p).resolvingSymlinksInPath().path:nil}
try need(corePaths==[URL(fileURLWithPath:env["CONTACT_CORE_EXPECTED"]!).resolvingSymlinksInPath().path],"actual native Core path")
try emit(["kind":"result","status":status,"newPositiveFrames":rows,"endTick":frame.metadata.tick,"endSimTime":frame.metadata.simTime,"corePaths":corePaths,"oldApproachOrReleaseReplayed":false,"WorldBuilds":0,"AppLaunches":0])
