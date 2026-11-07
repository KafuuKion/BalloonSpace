import Foundation
import Darwin
import MachO
@testable import BalloonCore

struct ProbeError:Error {let reason:String}
func need(_ value:Bool,_ why:String)throws {if !value {throw ProbeError(reason:why)}}
func emit(_ row:[String:Any])throws {print(String(data:try JSONSerialization.data(withJSONObject:row,options:[.sortedKeys]),encoding:.utf8)!);fflush(stdout)}
func bits(_ q:[Vector2])->[UInt64] {q.flatMap{[$0.x.bitPattern,$0.y.bitPattern]}}
func cross(_ a:[Vector2],_ b:[Vector2],_ na:[Int],_ nb:[Int])->Bool {
 for i in a.indices {for j in b.indices {
  let p=a[i],q=a[na[i]],r=b[j],s=b[nb[j]]
  if (q-p).cross(r-p)*(q-p).cross(s-p)<0 && (s-r).cross(p-r)*(s-r).cross(q-r)<0 {return true}
 }};return false
}
func canonical(_ data:Data)throws->Data {
 var cp=try JSONSerialization.jsonObject(with:data) as! [String:Any]
 var bodies=cp["bodies"] as! [[String:Any]]
 for i in bodies.indices {for key in ["body","gas"] {
  bodies[i][key]=try JSONSerialization.jsonObject(with:Data(base64Encoded:bodies[i][key] as! String)!)
 }}
 cp["bodies"]=bodies;return try JSONSerialization.data(withJSONObject:cp,options:[.sortedKeys])
}

do {
 let env=ProcessInfo.processInfo.environment
 setenv("BALLOON_R141_REFERENCE_DOMAIN_SEPARATION","1",1)
 setenv("BALLOON_R141_CAPTURE_CONTACT_SYSTEM","0",1)
 setenv("BALLOON_R141_STAGE_GEOMETRY_DIAGNOSTICS","1",1)
 setenv("VECLIB_MAXIMUM_THREADS","1",1)
 let resources=URL(fileURLWithPath:env["CONTROL_RESOURCES"]!),output=URL(fileURLWithPath:env["CONTROL_OUTPUT"]!)
 try FileManager.default.createDirectory(at:output,withIntermediateDirectories:true)
 let recipe=try LocalNeckMaterialRecipe.prepare(indexData:Data(contentsOf:resources.appendingPathComponent("NC7/accepted-index.json")),resourceData:Data(contentsOf:resources.appendingPathComponent("NC7/assets/notes.nc7geometry.json")),family:"notes",policy:.notesCurrent1xSingleBodyV1)
 var settings=PhysicsSettings();settings.gravity=0
 let obstacle=ObstacleSnapshot(timestamp:0,displays:[.init(id:1,frame:.init(x:0,y:0,width:4,height:4))],windows:[])
 let restoredWorld=PhysicsWorld.makeSharedWetReferenceFuture(settings:settings,rng:RandomSource(seed:917),birthMaterialPolicies:[.notes:.authenticatedLocalNeck(recipe)],selectedEmptyExperimentPolicy:.completionInstantaneous,selectedPresetInflationExperimentPolicy:.quinticCompensatedFromEmpty)
 let terminal=try Data(contentsOf:URL(fileURLWithPath:env["CONTROL_CHECKPOINT"]!))
 let restoredFrame=try restoredWorld.restoreOwnedCheckpoint(terminal,obstacles:obstacle,assets:[recipe.sourceBoundAsset])
 let recaptured=try restoredWorld.captureOwnedCheckpoint()
 try need(try canonical(terminal)==canonical(recaptured),"accepted recovery terminal full nested checkpoint restores exactly")
 try emit(["kind":"check","name":"primary_terminal_full_nested_checkpoint_restore","passed":true,"restoredTick":restoredFrame.metadata.tick,"newPhysicalFrames":0])
 let world=PhysicsWorld.makeSharedWetReferenceFuture(settings:settings,rng:RandomSource(seed:917),birthMaterialPolicies:[.notes:.authenticatedLocalNeck(recipe)],selectedEmptyExperimentPolicy:.completionInstantaneous,selectedPresetInflationExperimentPolicy:.quinticCompensatedFromEmpty)
 world.transactionalFrames=true
 _=try world.stepOwned(realElapsed:0,obstacles:obstacle,commands:[.registerMesh(recipe.sourceBoundAsset)],substepsPerFrame:1)
 var frame:OwnedWorldFrame?=nil
 for x in [1.0,2.0,3.0] {
  frame=try world.stepOwned(realElapsed:0,obstacles:obstacle,commands:[.setNextGas(species:.air),.positionedBirth(shape:.notes,color:.ice,decor:.none,placement:.init(position:.init(x:x,y:2),layer:.normal,neckSoftnessDefault:50,sizeScale:0.25,initialFill:1))],substepsPerFrame:1)
 }
 try need(frame!.metadata.balloons.count==3,"three actual legal independent source-bound bodies")
 let bodies=frame!.metadata.balloons.map{world.body(of:$0.id)!},previous=bodies.map{$0.solverPositions}
 let before=try world.captureOwnedCheckpoint();try before.write(to:output.appendingPathComponent("normal-before.checkpoint"),options:.withoutOverwriting)
 let normal=try world.stepOwned(realElapsed:1.0/480,obstacles:obstacle,commands:[],substepsPerFrame:1)
 for (i,b) in bodies.enumerated() {
  let values=b.referencePredictionAccounting
  guard let origin=values["acceptedOriginPositions"] as? [[Double]],let history=values["acceptedOriginHistory"] as? [[Double]] else {throw ProbeError(reason:"actual reference origin diagnostics")}
  let decode:([[Double]])->[Vector2]={$0.map{Vector2(x:$0[0],y:$0[1])}}
  try need(bits(decode(origin))==bits(previous[i]) && bits(decode(history))==bits(previous[i]),"normal nonoverlap does not transport q/history")
 }
 try emit(["kind":"check","name":"actual_normal_three_body_positive_step_zero_transport_origin","passed":true,"tick":normal.metadata.tick,"positiveFrames":1])
 let stable=try world.captureOwnedCheckpoint(),stableBits=bodies.map{bits($0.positions)+bits($0.previousPositions)+bits($0.velocities)+$0.masses.map(\.bitPattern)}
 var solver=ContactSolver();solver.capsuleRadius=PhysicsWorld.diagnosticsCapsuleRadius
 let allPairs=[(0,1),(0,2),(1,2)]
 func admit(_ q:[[Vector2]],_ t:[Vector2],pairs:[(Int,Int)],sides:ContactSolver.StaticWindowSides=[])throws->[Vector2] {
  var overlapping=Set<Int>()
  return try solver.admitRecoveryTranslations(positions:q,translations:t,balloons:bodies,externalClosurePairs:pairs,initiallyOverlapping:&overlapping,recoveryPairs:Set(pairs.map{min($0.0,$0.1)*bodies.count+max($0.0,$0.1)}),staticWindowSides:sides)
 }
 let ordinary=bodies.map{$0.solverPositions},free=[Vector2(x:0.002,y:0),.zero,.zero]
 let acceptedFree=try admit(ordinary,free,pairs:allPairs)
 try need(bits(acceptedFree)==bits(free),"ordinary legal full translation remains unchanged")
 try emit(["kind":"check","name":"ordinary_legal_full_translation","passed":true])
 // A real third body's shape is rotated by pi (orientation preserved) and
 // positioned with an exterior 0.5mm gap at the facing horizontal supports.
 let a=ordinary[0],raw=ordinary[2].map{Vector2(x:-$0.x,y:-$0.y)}
 let amax=a.map(\.x).max()!,cmin=raw.map(\.x).min()!
 let ay=a.filter{$0.x==amax}.map(\.y),cy=raw.filter{$0.x==cmin}.map(\.y)
 let shift=Vector2(x:amax+0.0005-cmin,y:ay.reduce(0,+)/Double(ay.count)-cy.reduce(0,+)/Double(cy.count))
 let third=raw.map{$0+shift},geometry=[a,ordinary[1],third]
 let requested=geometry[0].map{$0+free[0]}
 try need(!cross(a,third,bodies[0].nextVertex,bodies[2].nextVertex) && cross(requested,third,bodies[0].nextVertex,bodies[2].nextVertex),"third fixture starts legal and full request really crosses")
 let missing=try admit(geometry,free,pairs:[(0,1)])
 try need(bits(missing)==bits(free),"missing-third negative control must expose full unsafe request")
 let protected=try admit(geometry,free,pairs:allPairs)
 try need(protected[0].x>0 && protected[0].x<free[0].x,"complete third domain must limit positive travel")
 let safe=geometry[0].map{$0+protected[0]}
 try need(!cross(safe,third,bodies[0].nextVertex,bodies[2].nextVertex),"actual admitted third-body endpoint cannot proper-cross")
 try emit(["kind":"check","name":"third_body_complete_domain_and_missing_domain_negative_control","passed":true,"requestedM":free[0].x,"admittedM":protected[0].x])
 try emit(["kind":"third-geometry","aBits":a.map{[$0.x.bitPattern,$0.y.bitPattern]},"thirdBits":third.map{[$0.x.bitPattern,$0.y.bitPattern]},"requestedBits":requested.map{[$0.x.bitPattern,$0.y.bitPattern]},"acceptedBits":safe.map{[$0.x.bitPattern,$0.y.bitPattern]},"aNext":bodies[0].nextVertex,"thirdNext":bodies[2].nextVertex])
 var wall=ContactSolver.StaticWindowSides(vertexCounts:bodies.map{$0.vertexCount})
 let offset=a.map(\.x).min()!-0.0005,plane=wall.addPlane(bodyIndex:0,normal:Vector2(x:1,y:0),offset:offset)
 for v in a.indices {wall.add(vertex:v,plane:plane)}
 let left=[Vector2(x:-0.002,y:0),.zero,.zero]
 let noWall=try admit(ordinary,left,pairs:allPairs)
 try need(a.map{$0.x+noWall[0].x}.min()!<offset,"missing-wall negative control really enters the wall")
 let wallSafe=try admit(ordinary,left,pairs:allPairs,sides:wall)
 let minimum=a.map{$0.x+wallSafe[0].x}.min()!,roundoff=min(solver.capsuleRadius,0.00005)*Double.ulpOfOne.squareRoot()
 try need(wallSafe[0].x<0 && wallSafe[0].x>left[0].x && minimum>=offset-roundoff,"wall uses unchanged existing numerical row bound")
 try emit(["kind":"check","name":"wall_complete_domain_and_missing_plane_negative_control","passed":true,"requestedM":left[0].x,"admittedM":wallSafe[0].x,"minimumGapM":minimum-offset,"existingNumericalRoundoffM":roundoff])
 let after=try world.captureOwnedCheckpoint();try after.write(to:output.appendingPathComponent("normal-after-controls.checkpoint"),options:.withoutOverwriting)
 try need(try canonical(after)==canonical(stable),"pure admission must leave full nested World checkpoint unchanged")
 try need(bodies.map{bits($0.positions)+bits($0.previousPositions)+bits($0.velocities)+$0.masses.map(\.bitPattern)}==stableBits,"pure helper must not write any q/history/velocity/mass bit")
 try emit(["kind":"check","name":"pure_admission_full_checkpoint_and_physical_bits_read_only","passed":true])
 let paths=(0..<_dyld_image_count()).compactMap { i->String? in guard let n=_dyld_get_image_name(i) else{return nil};let p=String(cString:n);return URL(fileURLWithPath:p).lastPathComponent=="libBalloonCore.dylib" ? URL(fileURLWithPath:p).resolvingSymlinksInPath().path:nil }
 try need(paths==[URL(fileURLWithPath:env["CONTROL_CORE_EXPECTED"]!).resolvingSymlinksInPath().path],"exact actual Core image")
 try emit(["kind":"result","status":"BOUNDED_CONTROLS_PASS","actualNormalWorldPositiveFrames":1,"pureGeometryCalls":5,"missingDomainNegativeControls":2,"fullNestedCPUnchanged":true,"physicalBitsUnchanged":true,"corePaths":paths,"AppLaunches":0])
} catch {
 try? emit(["kind":"failure","error":String(describing:error),"furtherWorldGetters":false]);exit(1)
}
