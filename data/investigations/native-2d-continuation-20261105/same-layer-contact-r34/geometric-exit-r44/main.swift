import Foundation
import CryptoKit
import Darwin
import MachO
@testable import BalloonCore
struct Failure:Error {let reason:String}
func need(_ x:Bool,_ why:String)throws{if !x{throw Failure(reason:why)}}
func emit(_ row:[String:Any])throws{print(String(data:try JSONSerialization.data(withJSONObject:row,options:[.sortedKeys]),encoding:.utf8)!);fflush(stdout)}
struct CP:Decodable {struct Row:Decodable{let id:Int;let body:Data;let gas:Data};let bodies:[Row]}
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
  return ["id":r.id,"layer":r.layer.rawValue,"explicit":r.layerIsExplicit,"grabbed":r.isGrabbed,"pointBits":q.map{[$0.x.bitPattern,$0.y.bitPattern]},"loops":b.loopRanges.map{[$0.start,$0.count]},"centroid":[b.solverCentroid.x,b.solverCentroid.y],"effectiveRadius":sqrt(area/Double.pi),"mass":b.solverTotalMass,"maxSpeed":b.maxSpeed()]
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

func inventory(_ data:Data)throws->Data {
 let cp=try JSONDecoder().decode(CP.self,from:data)
 let fields=try cp.bodies.map { row -> [String:Any] in
  let gas=try JSONSerialization.jsonObject(with:row.gas) as! [String:Any]
  return ["id":row.id,"mixtures":gas["mixtures"]!,"standardMoles":gas["standardMoles"]!,"maxMoles":gas["maxMoles"]!,"speciesIDs":gas["speciesIDs"]!,"links":gas["links"]!]
 }
 return try JSONSerialization.data(withJSONObject:fields,options:[.sortedKeys])
}
let initialStock=try inventory(initial)
func canonical(_ data:Data)throws->Data {
 var cp=try JSONSerialization.jsonObject(with:data) as! [String:Any]
 var bodies=cp["bodies"] as! [[String:Any]]
 for i in bodies.indices {for field in ["body","gas"] {bodies[i][field]=try JSONSerialization.jsonObject(with:Data(base64Encoded:bodies[i][field] as! String)!)}}
 cp["bodies"]=bodies;return try JSONSerialization.data(withJSONObject:cp,options:[.sortedKeys])
}
let classifyBodies=frame.metadata.balloons.map{world.body(of:$0.id)!}
let classification=try ContactSolver().currentMaterialOverlapPairs(positions:classifyBodies.map{$0.solverPositions},balloons:classifyBodies,pairs:[(0,1)])
try need(classification==Set([1]),"actual saved overlap remains outside radius proxy")
try need(try canonical(initial)==canonical(world.captureOwnedCheckpoint()),"overlap classification full checkpoint read-only")
try emit(["kind":"actual-material-overlap","initialOverlapPairKeys":classification.sorted(),"fullCheckpointUnchanged":true,"newWorldsBeyondContinuation":0])
func pairAudit(_ previous:[Int:[Vector2]])throws->[[String:Any]] {
 let phases=Mirror(reflecting:world).children.first{$0.label=="r141ContactPhasePoses"}?.value as? [[String:Any]] ?? []
 guard let pred=phases.last(where:{$0["phase"] as? String == "prediction-out"}),let phaseBodies=pred["bodies"] as? [[String:Any]] else{throw Failure(reason:"missing actual prediction phase")}
 return try frame.metadata.balloons.map { row in
  let body=world.body(of:row.id)!,a=body.referencePredictionAccounting
  guard let pb=phaseBodies.first(where:{$0["bodyID"] as? Int == row.id}),let t=pb["acceptedTransport"] as? [Double],t.count==2,
        let origin=a["acceptedOriginPositions"] as? [[Double]],let history=a["acceptedOriginHistory"] as? [[Double]],
        let shared=pb["sharedOrigin"] as? [[Double]] else{throw Failure(reason:"missing accepted transport origin values")}
  let v=Vector2(x:t[0],y:t[1]);let expected=(t[0]==0 && t[1]==0) ? previous[row.id]!:previous[row.id]!.map{$0+v}
  let decode:([[Double]])->[Vector2]={$0.map{Vector2(x:$0[0],y:$0[1])}}
  try need(bits(decode(origin))==bits(expected),"accepted physical origin must be prior q plus actual admitted transport")
  try need(bits(decode(history))==bits(expected),"prediction history must equal translated accepted origin")
  try need(bits(decode(shared))==bits(expected),"shared contact origin must equal the SAME translated accepted origin")
  try need(v.length<=PhysicsWorld.deepOverlapTotalStep+64*Double.ulpOfOne,"existing body transport cap")
  return ["id":row.id,"translationM":t,"originHistorySharedBitsExact":true]
 }
}
var rows=0,status="BOUNDED_WINDOW_ENDED_STILL_OVERLAPPING",lastBefore=initial,clearAt:Int?=nil,previousPose=[Int:[Vector2]]()

try emit(["kind":"restoration","qhvMassBitsExact":true,"sourceTick":frame.metadata.tick,"sourceSimTime":frame.metadata.simTime,"deepRatio":PhysicsWorld.deepOverlapRatio,"deepStepM":PhysicsWorld.deepOverlapStep,"deepTotalStepM":PhysicsWorld.deepOverlapTotalStep,"frameLimit":128,"initialSourceNotReplayed":true])
try emit(dataRow(frame,0));try need(try overlap(),"source must still overlap")
for i in 1...128 {
 lastBefore=try world.captureOwnedCheckpoint();previousPose=Dictionary(uniqueKeysWithValues:frame.metadata.balloons.map{($0.id,world.body(of:$0.id)!.solverPositions)})
 var advanced=false
 do {let next=try world.stepOwned(realElapsed:1.0/480,obstacles:obstacles,commands:[],substepsPerFrame:1)
  advanced=true
  try need(next.metadata.simTime>frame.metadata.simTime,"no positive progress")
  frame=next;rows+=1;try emit(dataRow(frame,i))
  let audit=try pairAudit(previousPose);let now=try world.captureOwnedCheckpoint();try need(try inventory(now)==initialStock,"closed exact gas stock/reference inventory")
  try emit(["kind":"accepted-origin-audit","newFrame":i,"bodies":audit,"inventoryExact":true])
  if i==1 {try now.write(to:output.appendingPathComponent("first-accepted.checkpoint"),options:.withoutOverwriting)}
  let stillOverlapping=try overlap()
  if !stillOverlapping && clearAt==nil {clearAt=i}
  if let first=clearAt {
   if stillOverlapping {status="CLEARED_THEN_REENTERED";break}
   if i-first>=8 {status="MATERIAL_OVERLAP_CLEARED_AND_EIGHT_STEPS_HELD";break}
  }
 }catch{status=advanced ? "AUDIT_FAILED":"WORLD_REJECTED";try emit(["kind":"rejection","newFrame":i,"worldAdvanceReturned":advanced,"error":String(describing:error)]);_ = world.emitRefusalDiagnostic();ContactSolver.emitCapturedNumericalContactSystem();break}
}
try lastBefore.write(to:output.appendingPathComponent("last-before.checkpoint"),options:.withoutOverwriting)
if status != "WORLD_REJECTED" {
 try world.captureOwnedCheckpoint().write(to:output.appendingPathComponent("terminal.checkpoint"),options:.withoutOverwriting)
} else {
 try emit(["kind":"terminal-checkpoint-omitted","reason":"actual World refusal may quarantine body; stop without another getter or retry"])
}
let corePaths=(0..<_dyld_image_count()).compactMap{index->String? in guard let n=_dyld_get_image_name(index)else{return nil};let p=String(cString:n);return URL(fileURLWithPath:p).lastPathComponent=="libBalloonCore.dylib" ? URL(fileURLWithPath:p).resolvingSymlinksInPath().path:nil}
try need(corePaths==[URL(fileURLWithPath:env["CONTACT_CORE_EXPECTED"]!).resolvingSymlinksInPath().path],"actual native Core path")
try emit(["kind":"result","status":status,"newPositiveFrames":rows,"firstClearNewFrame":clearAt as Any? ?? NSNull(),"endTick":frame.metadata.tick,"endSimTime":frame.metadata.simTime,"corePaths":corePaths,"oldApproachOrReleaseReplayed":false,"CoreBuildsForHost":0,"AppLaunches":0])
