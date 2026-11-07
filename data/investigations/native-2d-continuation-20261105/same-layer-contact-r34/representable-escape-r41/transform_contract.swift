import Foundation
import Darwin
import MachO
@testable import BalloonCore
struct ProbeError:Error {let reason:String}
func need(_ b:Bool,_ why:String)throws {if !b {throw ProbeError(reason:why)}}
func bits(_ q:[Vector2])->[UInt64] {q.flatMap{[$0.x.bitPattern,$0.y.bitPattern]}}
func emit(_ row:[String:Any])throws {print(String(data:try JSONSerialization.data(withJSONObject:row,options:[.sortedKeys]),encoding:.utf8)!);fflush(stdout)}
do {
 let env=ProcessInfo.processInfo.environment
 setenv("BALLOON_R141_REFERENCE_DOMAIN_SEPARATION","1",1)
 setenv("BALLOON_R141_CAPTURE_CONTACT_SYSTEM","0",1)
 setenv("VECLIB_MAXIMUM_THREADS","1",1)
 let resources=URL(fileURLWithPath:env["CONTRACT_RESOURCES"]!)
 let recipe=try LocalNeckMaterialRecipe.prepare(indexData:Data(contentsOf:resources.appendingPathComponent("NC7/accepted-index.json")),resourceData:Data(contentsOf:resources.appendingPathComponent("NC7/assets/notes.nc7geometry.json")),family:"notes",policy:.notesCurrent1xSingleBodyV1)
 var settings=PhysicsSettings();settings.gravity=0
 let world=PhysicsWorld.makeSharedWetReferenceFuture(settings:settings,rng:RandomSource(seed:917),birthMaterialPolicies:[.notes:.authenticatedLocalNeck(recipe)],selectedEmptyExperimentPolicy:.completionInstantaneous,selectedPresetInflationExperimentPolicy:.quinticCompensatedFromEmpty)
 let obstacle=ObstacleSnapshot(timestamp:0,displays:[.init(id:1,frame:.init(x:0,y:0,width:4,height:4))],windows:[])
 let frame=try world.restoreOwnedCheckpoint(Data(contentsOf:URL(fileURLWithPath:env["CONTRACT_CHECKPOINT"]!)),obstacles:obstacle,assets:[recipe.sourceBoundAsset])
 guard let id=frame.metadata.balloons.first?.id,let body=world.body(of:id),let throat=body.worldRegionInputs.first(where:{$0.isThroat}),let proxy=SoftBalloon.nozzleOrientationMeasure(body.positions,ids:throat.vertexIDs) else {throw ProbeError(reason:"source negative-proxy reference body")}
 try need(body.useCurrentNumericalEndpoint && body.runtimeBackend == .reference,"same actual current reference route")
 try need(proxy.area<=0 || proxy.floatArea<=0,"fixture must carry real accepted nonpositive artificial throat proxy")
 let loops=body.loopRanges.map{Array($0.start..<($0.start+$0.count))}
 let domain=try OrientedBoundaryDomain(outer:loops[0],holes:Array(loops.dropFirst()))
 try domain.validateReportingConflict(in:body.positions,allowBoundaryContact:true)
 let q=body.positions,h=body.previousPositions,v=body.velocities,m=body.masses
 let translation=Vector2(x:-1.0/1024,y:0)
 let expectPass=env["CONTRACT_EXPECT_PASS"]=="1"
 var accepted=false,rejection=""
 do {try body.translateExternalCommitted(by:translation,shiftPrevious:true,hardContactValidator:nil);accepted=true}
 catch {rejection=String(describing:error)}
 if expectPass {
  try need(accepted,"new full-material transform must pass: "+rejection)
  try need(bits(body.positions)==bits(q.map{$0+translation}) && bits(body.previousPositions)==bits(h.map{$0+translation}),"actual Root transport q/history exactly translated")
  try need(bits(body.velocities)==bits(v) && body.masses.map(\.bitPattern)==m.map(\.bitPattern),"pure accepted transport preserves v/m bits")
  try domain.validateReportingConflict(in:body.positions,allowBoundaryContact:true)
 } else {
  try need(!accepted && rejection.contains("contact_provenance_transform_nozzle"),"old gate must reject specifically the artificial proxy")
  // The old refusal may quarantine the body. No subsequent getter is used.
 }
 let paths=(0..<_dyld_image_count()).compactMap { i->String? in guard let n=_dyld_get_image_name(i) else{return nil};let p=String(cString:n);return URL(fileURLWithPath:p).lastPathComponent=="libBalloonCore.dylib" ? URL(fileURLWithPath:p).resolvingSymlinksInPath().path:nil }
 try need(paths==[URL(fileURLWithPath:env["CONTRACT_CORE_EXPECTED"]!).resolvingSymlinksInPath().path],"actual precise old/new native image")
 try emit(["kind":"result","status":expectPass ? "NEW_CURRENT_MATERIAL_TRANSFORM_PASS":"OLD_PROXY_GATE_EXPECTED_REJECTION","oldProxyAreaM2":proxy.area,"oldProxyFloatAreaM2":proxy.floatArea,"actualMaterialDomainValidBefore":true,"actualTransformAccepted":accepted,"error":rejection,"qHistoryTransportBitsExact":expectPass,"velocityMassBitsUnchanged":expectPass,"newPhysicalFrames":0,"corePaths":paths,"AppLaunches":0])
} catch {try? emit(["kind":"failure","error":String(describing:error),"furtherWorldGetters":false]);exit(1)}
