#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT
#if BALLOON_SELECTED_HOLE_UNPUBLISHED_DYNAMICS_PROBE
import Foundation

/// Immutable diagnostic schedule: exact r6 prefix, then ONE split nominal interval.
struct SelectedHoleDiagnosticSchedule {
 enum Failure:Error {case unsupportedSplit, exhausted, familyMismatch, command}
 enum TailMode:String,CaseIterable {case none, originalH, fixedSplit}
 let family:PreparedApprovedHoleGeometry.Family
 let split:Int
 let prefixSteps:Int
 let tailMode:TailMode
 static let nominalDT=1.0/240
 var repairedEndStep:Int {prefixSteps+split}
 var commandTailTicks:Int {family == .donut ? 1 : 5}
 var tailNominalTicks:Int {tailMode == .none ? 0 : commandTailTicks+12}
 var tailSubstepsPerTick:Int {tailMode == .fixedSplit ? split : 1}
 var tailSteps:Int {tailNominalTicks*tailSubstepsPerTick}
 var count:Int {repairedEndStep+tailSteps}
 var nominalEmptyBoundaryStep:Int {repairedEndStep+commandTailTicks*tailSubstepsPerTick}
 var telemetryRowLimit:Int {tailMode == .none ? 512 : 4096}
 init(family:PreparedApprovedHoleGeometry.Family,split:Int,tailMode:TailMode = .none) throws {
  guard [1,2,4,8].contains(split),tailMode == .none || [4,8].contains(split) else {throw Failure.unsupportedSplit}
  let h=Self.nominalDT/Double(split)
  guard Array(repeating:h,count:split).reduce(0,+)==Self.nominalDT,h*Double(split)==Self.nominalDT else {throw Failure.unsupportedSplit}
  self.family=family;self.split=split;self.tailMode=tailMode;prefixSteps=family == .donut ? 119 : 115
 }
 func duration(at index:Int) throws -> Double {
  guard index>=0,index<count else {throw Failure.exhausted}
  if index<prefixSteps {return Self.nominalDT}
  if index<repairedEndStep || tailMode == .fixedSplit {return Self.nominalDT/Double(split)}
  return Self.nominalDT
 }
}
struct SelectedHoleDiagnosticRow {
 let event:String
 let sequence:Int
 let attemptedStep:Int
 let dt:Double
 let values:[String:Double]
}

/// Compile-flag-only capability. No public initializer, archive, or World route.
final class SelectedHoleUnpublishedDynamicsPermit {
 enum Failure:Error {case binding,budget,reentry}
 struct Epoch:Equatable {let root:ObjectIdentifier;let generation:UInt64;let revision:UInt64}
 private let owner:ObjectIdentifier
 private let incarnation:UUID
 private let reference:String
 private let thread:Thread
 private let maximumSteps:Int
 private let schedule:SelectedHoleDiagnosticSchedule?
 private var armedDT:Double?
 private let fixedDiagnosticTelemetry:Bool
 var recordsTargetTelemetry:Bool {armed && (fixedDiagnosticTelemetry || schedule.map {usedSteps>$0.prefixSteps} == true)}
 var recordsRepairInterval:Bool {armed && schedule.map {usedSteps>$0.prefixSteps && usedSteps<=$0.repairedEndStep} == true}
 var recordsTailInterval:Bool {armed && schedule.map {usedSteps>$0.repairedEndStep} == true}
 var diagnosticRowLimit:Int {fixedDiagnosticTelemetry ? 32768 : (schedule?.telemetryRowLimit ?? 512)}
 var diagnosticAttempt:Int {usedSteps}
 var diagnosticDT:Double {armedDT ?? 0}
 private var worldFixtureStopped=false
 private var usedSteps=0
 private var armed=false
 private var consumed=false
 private var epoch:Epoch?
 fileprivate init(owner:SoftBalloon,maximumSteps:Int,schedule:SelectedHoleDiagnosticSchedule? = nil,fixedDiagnosticTelemetry:Bool = false) throws {
  guard (1...4096).contains(maximumSteps),let reference=owner.selectedGasReferenceIdentity,
        owner.selectedHoleMaterialIdentity != nil,owner.provenanceCommittedGeneration>0 else {throw Failure.binding}
  guard schedule == nil || schedule!.count == maximumSteps else {throw Failure.binding}
  self.schedule=schedule;self.fixedDiagnosticTelemetry=fixedDiagnosticTelemetry
  self.owner=ObjectIdentifier(owner);incarnation=owner.provenanceIncarnation;self.reference=reference
  thread=Thread.current;self.maximumSteps=maximumSteps
 }
 func matches(owner:SoftBalloon,incarnation:UUID,reference:String)->Bool {
  self.owner==ObjectIdentifier(owner) && self.incarnation==incarnation && self.reference==reference && thread===Thread.current
 }
 fileprivate func checkAvailable() throws {
  guard thread===Thread.current,!armed else {throw Failure.reentry}
  guard usedSteps<maximumSteps else {throw Failure.budget}
 }
 fileprivate func nextDuration() throws -> Double {
  try checkAvailable()
  return try schedule?.duration(at:usedSteps) ?? (1.0/240)
 }
 fileprivate func arm(epoch:Epoch,dt:Double) throws {
  guard thread===Thread.current,!armed else {throw Failure.reentry}
  guard usedSteps<maximumSteps else {throw Failure.budget}
  let expected=try schedule?.duration(at:usedSteps) ?? (1.0/240)
  guard dt.isFinite,dt>0,dt.bitPattern==expected.bitPattern else {throw Failure.binding}
  usedSteps+=1;self.epoch=epoch;armedDT=dt;armed=true;consumed=false
 }
 fileprivate func close() {armed=false;epoch=nil;armedDT=nil}
 func consume(owner:SoftBalloon,incarnation:UUID,reference:String,epoch:Epoch,dt:Double) throws {
  guard matches(owner:owner,incarnation:incarnation,reference:reference),armed,!consumed,
        self.epoch==epoch,dt.isFinite,dt>0,armedDT?.bitPattern==dt.bitPattern else {throw Failure.binding}
  guard usedSteps<=maximumSteps else {throw Failure.budget}
  consumed=true
 }
}

/// Owns a fresh unpublished pair; callers receive copied observations, never owners.
/// A failed step ends this probe. No repair/retry, world registration or archive path.
final class SelectedHoleUnpublishedDynamicsProbe {
 enum MeshDiagnosticMode {case disabled, tracedV1, mappedV3}
 private let meshDiagnosticMode:MeshDiagnosticMode
 private var bodyReturnedTime=0.0
 private var physicalPostchecksTime=0.0
 private var completeSnapshotTime=0.0
 private var gasReturnedCount=0,bodyReturnedCount=0,physicalPostchecksCount=0,completeSnapshotCount=0
#if BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
 private var lastCompleteSnapshot:SelectedHoleMappedMeshAdmissionV2.Snapshot?
 func mappedSnapshot() throws -> SelectedHoleMappedMeshAdmissionV2.Snapshot? {
  guard thread===Thread.current,!stopped else {throw Failure.stopped}
  return lastCompleteSnapshot
 }
 func physicalDigest() throws -> String {
  guard thread===Thread.current else {throw Failure.stopped}
  return try body.holeV3PhysicalDigest()
 }
 func mappedReadback() throws -> HoleV2Readback {
  guard thread===Thread.current,!stopped,meshDiagnosticMode == .mappedV3 else {throw Failure.stopped}
  return try body.copyHoleV2Readback()
 }
 func lastAdmissionInput(selected:Bool = false) throws -> SoftBalloon.HoleV3AdmissionInput? {
  guard thread===Thread.current else {throw Failure.stopped}
  return try body.holeV3AdmissionInputCopy(selected:selected)
 }
 func admissionTrace() throws -> [SoftBalloon.HoleV3AdmissionRow] {
  guard thread===Thread.current else {throw Failure.stopped}
  return try body.holeV3TraceCopy()
 }
#endif
 func publicationProgress() throws -> (gasCount:Int,bodyCount:Int,physicalCount:Int,snapshotCount:Int,bodyReturned:Double,physicalPostchecks:Double,completeSnapshots:Double) {
  guard thread===Thread.current else {throw Failure.stopped}
  return (gasReturnedCount,bodyReturnedCount,physicalPostchecksCount,completeSnapshotCount,bodyReturnedTime,physicalPostchecksTime,completeSnapshotTime)
 }

 enum Failure:Error {case stopped,observationHook,telemetryResourceRefusal,nonfinite,geometry,physicalGuardChanged}
 struct FailureObservation {
  let accepted=false
  let attemptedPositions:[Vector2];let attemptedVelocities:[Vector2]
  let currentRootGeneration:UInt64;let lastAcceptedGeneration:UInt64?
  let currentMoles:Double;let pendingMoles:Double;let stages:[String]
 }
 struct Observation {
  let accepted=true
  let steps:Int
  let positions:[Vector2]
  let velocities:[Vector2]
  let stages:[String]
  let generation:UInt64
  let moles:Double
  let pendingMoles:Double
  let bodyArea:Double
  let terminalArea:Double
  let maximumCapRatio:Double
  let mappedGeometryValid:Bool
  let referenceIdentity:String
  let filterCalls:Int
  let filterCertified:Int
  let filterProtectedAreaCount:Int?
 }
 struct Configuration {
  let environment:GasEnvironment;let settings:PhysicsSettings;let options:SolverOptions
  let localSoftness:Double;let dt:Double;let maximumSteps:Int;let sourceIdentity:String
 }
 private let schedule:SelectedHoleDiagnosticSchedule?
 private var rampIssued=false
 private var gasAdvancedTime=0.0
 private var acceptedMechanicalTime=0.0
 private var partitionGasTime=0.0
 private var partitionAcceptedTime=0.0
 private var tailGasTime=0.0
 private var tailAcceptedTime=0.0
 private let stepLimit:Int
 var configuration:Configuration {Configuration(environment:environment,settings:settings,options:options,localSoftness:50,dt:Self.dt,maximumSteps:stepLimit,sourceIdentity:packet.geometry.referenceIdentity)}
 private let body:SoftBalloon
 private let gas:GasNetwork
 private let packet:SelectedHoleBirthPreparation
 private let permit:SelectedHoleUnpublishedDynamicsPermit
 private let environment:GasEnvironment
 private let settings:PhysicsSettings
 private let options:SolverOptions
 private let thread=Thread.current
 private var stopped=false
 private var completedSteps=0
 private var lastStages=[String]()
 private var lastAccepted:Observation?
 static let version="selected-hole-unpublished-fixed-step-probe/1"
 static let dt=1.0/240
 private static func requirePhysicalGuards() throws {
  guard ContactSolver.selfCCDEnabled,SoftBalloon.neckWidthClampEnabled,SoftBalloon.knotBeyondClampEnabled,
        SoftBalloon.nozzleTargetSqueezeCapEnabled,SoftBalloon.foldSelfIntersectionMinRing==3 else {throw Failure.physicalGuardChanged}
 }
 /// Common-material recipe remains local softness50; no unreviewed mutable recipe controls.
 init(packet:SelectedHoleBirthPreparation,maximumSteps:Int,schedule:SelectedHoleDiagnosticSchedule? = nil,meshDiagnosticMode:MeshDiagnosticMode = .disabled,captureAdmissionOrdinal:Int? = nil) throws {
  try Self.requirePhysicalGuards()
  self.meshDiagnosticMode=meshDiagnosticMode
  guard meshDiagnosticMode == .disabled || (schedule == nil && maximumSteps == 133) else {throw Failure.physicalGuardChanged}
#if !BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
  guard meshDiagnosticMode == .disabled else {throw Failure.physicalGuardChanged}
#endif
  guard schedule == nil || (schedule!.family==packet.geometry.content.family && schedule!.count==maximumSteps) else {throw SelectedHoleDiagnosticSchedule.Failure.familyMismatch}
  self.schedule=schedule
  self.packet=packet;stepLimit=maximumSteps
  var settings=PhysicsSettings();settings.gravity=0;settings.softness=50
  settings.skinLeakEnabled=false;settings.nozzleLeakEnabled=false;settings.overInflationRecoverySlider=0
  settings.majorChangeTransitionDuration=0.5;self.settings=settings
  environment = .make(medium:.air,pressure:PhysicsConstants.standardAtmosphere,gravity:0)
  var o=SolverOptions();o.shapeMatchingBeta=SoftnessMapping.shapeMatchingBeta(50);o.tensionScale=SoftnessMapping.tensionScale(50)
  o.gravityEnabled=false;o.buoyancyEnabled=false;o.velocityRetentionPerSecond=0.4
  o.maxAreaCorrection=PhysicsWorld.maxAreaCorrectionPerSubstep;o.membraneBendingScale=PhysicsWorld.membraneBendingScale
  o.dragAngularClamp=PhysicsWorld.dragAngularClamp;o.throatTargetSmoothing=PhysicsWorld.throatTargetSmoothing
  o.throatPressureDeadband=PhysicsWorld.throatPressureDeadband;o.throatFollowsChamberInflation=PhysicsWorld.throatFollowsChamberInflation
  o.vibrationDamping=PhysicsWorld.vibrationDamping;o.contourCirculationDamping=PhysicsWorld.contourCirculationDamping
  o.vibrationDampingTau=PhysicsWorld.vibrationDampingTau;o.maxBendingCorrection=PhysicsWorld.maxBendingCorrection
  o.membraneIterations=PhysicsWorld.membraneIterations;o.maxVertexSpeed=PhysicsWorld.maxVertexSpeed
  o.maxEdgeStretch=PhysicsWorld.maxEdgeStretch;o.membraneSolver=PhysicsWorld.membraneSolver
  o.implicitMaxStride=PhysicsWorld.implicitMaxStride;o.removeShapeMatchingSpin=true
  o.membraneRelax=PhysicsWorld.membraneRelax;o.membraneTransport=PhysicsWorld.membraneTransport
  options=o
  let pair=try packet.makeInstalledUnpublishedBirth();body=pair.0;gas=pair.1
#if BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
  if meshDiagnosticMode != .disabled {
   let inventory=pair.1
   try body.installHoleV3Diagnostic(prepared:packet.geometry,enableMappedMesh:meshDiagnosticMode == .mappedV3,
    captureOrdinal:captureAdmissionOrdinal,stocks:{[weak inventory] in guard let inventory else {return nil};return (inventory.totalMoles,inventory.pendingMoles)})
  }
#endif
  try body.prepareSelectedGasReferenceBirth(env:environment,options:options)
  try body.sealColdProvenance(reason:Self.version)
  permit=try SelectedHoleUnpublishedDynamicsPermit(owner:body,maximumSteps:maximumSteps,schedule:schedule,fixedDiagnosticTelemetry:meshDiagnosticMode != .disabled)
  try body.installUnpublishedHoleDynamicsPermit(permit)
  lastAccepted=try captureAcceptedObservation(requireComplete:false)
 }
 func ramp(to target:GasNetwork.GasTarget) throws {
  guard !stopped,thread===Thread.current else {throw Failure.stopped}
  do {
   try permit.checkAvailable()
   if schedule != nil || meshDiagnosticMode != .disabled {
    guard completedSteps==1,!rampIssued,target == .empty else {throw SelectedHoleDiagnosticSchedule.Failure.command}
   }
   rampIssued=true
   gas.rampTotal(to:target,species:.air,duration:0.5,env:environment)
   try gas.checkSelectedDryAdmission()
  } catch {stopped=true;throw error}
 }
 func lastAcceptedObservation() throws -> Observation {
  guard thread===Thread.current,let lastAccepted else {throw Failure.stopped}
  return lastAccepted
 }
 func failureDiagnostics() throws -> FailureObservation? {
  guard thread===Thread.current else {throw Failure.stopped}
  guard stopped else {return nil}
  return FailureObservation(attemptedPositions:body.positions,attemptedVelocities:body.velocities,
   currentRootGeneration:body.provenanceCommittedGeneration,lastAcceptedGeneration:lastAccepted?.generation,
   currentMoles:gas.totalMoles,pendingMoles:gas.pendingMoles,stages:lastStages)
 }
 private func captureAcceptedObservation(requireComplete:Bool = true) throws -> Observation {
  guard thread===Thread.current else {throw Failure.stopped}
  _=try body.unpublishedHoleProbeEpoch(permit)
  var valid=false
#if BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
  if meshDiagnosticMode == .mappedV3 {
   if requireComplete {
    guard let snapshot=try body.holeV3CompleteSnapshot() else {throw Failure.geometry}
    lastCompleteSnapshot=snapshot;valid=true
   } else {
    #if BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2
    valid = try body.holeV3HasAuthorizedGeometry()
    #else
    valid = try body.holeV3Geometry() != nil
    #endif
   } // Explicit geometry-only birth; same current-root validation, no cache invention.
  } else if case .geometry = packet.geometry.validateFinalBoundary(body.positions) {valid=true}
#else
  if case .geometry = packet.geometry.validateFinalBoundary(body.positions) {valid=true}
#endif
  let ratio=body.positions.indices.map{i in body.positions[i].distance(to:body.positions[body.nextVertex[i]])/(body.law.lambdaMax*body.restEdgeLengths[i]*0.999)}.max() ?? .nan
  return Observation(steps:completedSteps,positions:body.positions,velocities:body.velocities,stages:lastStages,
   generation:body.provenanceCommittedGeneration,moles:gas.totalMoles,pendingMoles:gas.pendingMoles,
   bodyArea:body.regions[0].signedBoundaryArea(in:body.positions),terminalArea:body.regions[1].signedBoundaryArea(in:body.positions),
   maximumCapRatio:ratio,mappedGeometryValid:valid,referenceIdentity:body.selectedGasReferenceIdentity ?? "missing",
   filterCalls:body.selectedPassiveFilterCalls,filterCertified:body.selectedPassiveFilterCertified,
   filterProtectedAreaCount:body.selectedPassiveFilterLastReceipt?.protectedAreaCount)
 }
 func diagnosticTelemetry() throws -> (rows:[SelectedHoleDiagnosticRow],overflow:Bool,gasAdvancedTime:Double,acceptedMechanicalTime:Double,partitionGasTime:Double,partitionAcceptedTime:Double,tailGasTime:Double,tailAcceptedTime:Double) {
  guard thread===Thread.current else {throw Failure.stopped}
  return (body.unpublishedHoleTelemetry,body.unpublishedHoleTelemetryOverflow,gasAdvancedTime,acceptedMechanicalTime,partitionGasTime,partitionAcceptedTime,tailGasTime,tailAcceptedTime)
 }
 private func recordDiagnosticStage(_ name:String) {
  guard permit.recordsTargetTelemetry else {return}
  let c=packet.geometry.content
  let q=HoleGeometryKernel.map(body.positions,mapping:c.mapping,float:false)
  let f=HoleGeometryKernel.map(body.positions,mapping:c.mapping,float:true)
  let qa=c.mapping.triangles.map {HoleGeometryKernel.determinant(q,$0)}
  let fa=c.mapping.triangles.map {HoleGeometryKernel.determinant(f,$0)}
  let face=c.family == .donut ? 6 : 2419
  let invalidFaceIDs=qa.indices.filter {!qa[$0].isFinite || !fa[$0].isFinite || qa[$0]<=PreparedApprovedHoleGeometry.areaTolerance || fa[$0]<=PreparedApprovedHoleGeometry.areaTolerance}
  var v:[String:Double]=["gasMoles":gas.totalMoles,"pendingMoles":gas.pendingMoles,
   "gasAdvancedTime":gasAdvancedTime,"acceptedMechanicalTime":acceptedMechanicalTime,
   "generation":Double(body.provenanceCommittedGeneration),
   "bodyActualArea":body.regions[0].signedBoundaryArea(in:body.positions),
   "terminalActualArea":body.regions[1].signedBoundaryArea(in:body.positions),
   "meshMinDouble":qa.min() ?? .nan,"meshMinFloat":fa.min() ?? .nan,
   "focalFaceDouble":qa[face],"focalFaceFloat":fa[face],
   "invalidFaceCount":Double(zip(qa,fa).filter {!$0.isFinite || !$1.isFinite || $0<=PreparedApprovedHoleGeometry.areaTolerance || $1<=PreparedApprovedHoleGeometry.areaTolerance}.count),
   "lastBodySolveSequence":Double(body.unpublishedHoleLastBodySolveSequence),
   "lastTerminalSolveSequence":Double(body.unpublishedHoleLastTerminalSolveSequence)]
  v["minimumDoubleFaceID"]=qa.indices.min {qa[$0]<qa[$1]}.map {Double($0)}
  v["minimumFloatFaceID"]=fa.indices.min {fa[$0]<fa[$1]}.map {Double($0)}
  for (slot,id) in invalidFaceIDs.enumerated() {v["invalidFaceID"+String(slot)]=Double(id)}
  v["bodySolveSequenceKnown"]=body.unpublishedHoleLastBodySolveSequence>=0 ? 1 : 0
  v["terminalSolveSequenceKnown"]=body.unpublishedHoleLastTerminalSolveSequence>=0 ? 1 : 0
  v["cachedTargetsMayPrecedeCurrentPose"]=1
  v["partitionGasTime"]=partitionGasTime
  v["partitionAcceptedTime"]=partitionAcceptedTime
  v["tailGasTime"]=tailGasTime
  v["tailAcceptedTime"]=tailAcceptedTime
  v["isRepairInterval"]=permit.recordsRepairInterval ? 1 : 0
  v["isTailInterval"]=permit.recordsTailInterval ? 1 : 0
  v["bodyCachedTargetArea"]=body.regions[0].targetArea
  v["terminalCachedTargetArea"]=body.regions[1].targetArea
  v["terminalImposedPressure"]=body.regions[1].imposedPressure
  v["terminalPressureReference"]=body.regions[1].targetPressureReference
  v["maximumCapRatio"]=body.positions.indices.map {i in body.positions[i].distance(to:body.positions[body.nextVertex[i]])/(body.law.lambdaMax*body.restEdgeLengths[i]*0.999)}.max()
  let domainCycles=[(Array(0..<c.loops[0].count),[c.bodyHole]),(c.bodyOuter,[c.bodyHole]),(c.nozzleMembers,[])]
  for (domainIndex,cycles) in domainCycles.enumerated() {
   for (precision,positions) in [("Double",body.positions),("Float",Array(f.prefix(body.positions.count)))] {
    do {let domain=try OrientedBoundaryDomain(outer:cycles.0,holes:cycles.1);try domain.validate(in:positions,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance);v["boundary\(domainIndex)Valid"+precision]=1}
    catch {v["boundary\(domainIndex)Valid"+precision]=0}
   }
  }
  v["maximumSpeed"]=body.velocities.map {$0.length}.max()
  body.recordUnpublishedHoleTelemetry("stage:"+name,values:v)
 }
 func step() throws -> Observation {
  guard !stopped,thread===Thread.current else {throw Failure.stopped}
  do {
   try Self.requirePhysicalGuards();try permit.checkAvailable()
   if schedule != nil || meshDiagnosticMode != .disabled,completedSteps>0,!rampIssued {throw SelectedHoleDiagnosticSchedule.Failure.command}
   let stepDT=try permit.nextDuration()
   guard SoftBalloon.diagnosticStageHook==nil else {throw Failure.observationHook}
   let epoch=try body.unpublishedHoleProbeEpoch(permit)
   try permit.arm(epoch:epoch,dt:stepDT) // Debit before any inventory update.
   lastStages=[]
   SoftBalloon.diagnosticStageHook = { [weak self] name,owner in
    guard let self,owner===self.body else {return};self.lastStages.append(name);self.recordDiagnosticStage(name)
   }
   var stepAccepted=false
   defer {if !stepAccepted {recordDiagnosticStage("refused-before-close")};SoftBalloon.diagnosticStageHook=nil;permit.close()}
   recordDiagnosticStage("before-gas")
   try gas.updateChecked(dt:stepDT,env:environment,settings:settings,tensionScale:options.tensionScale,nozzleOpen:!body.isTied)
   gasAdvancedTime+=stepDT;gasReturnedCount+=1
   if permit.recordsRepairInterval {partitionGasTime+=stepDT}
   if permit.recordsTailInterval {tailGasTime+=stepDT}
   lastStages.append("gas-update");recordDiagnosticStage("after-gas")
   try body.substep(dt:stepDT,env:environment,options:options)
   bodyReturnedTime+=stepDT;bodyReturnedCount+=1
   try body.checkSelectedGasReference();try gas.checkSelectedDryAdmission()
   if meshDiagnosticMode != .disabled,body.unpublishedHoleTelemetryOverflow {throw Failure.telemetryResourceRefusal}
   completedSteps+=1
   let observed=try captureAcceptedObservation(requireComplete:false)
   guard observed.positions.allSatisfy({$0.x.isFinite && $0.y.isFinite}),observed.velocities.allSatisfy({$0.x.isFinite && $0.y.isFinite}),observed.maximumCapRatio<=1,gas.totalLiquidVolume==0 else {throw Failure.nonfinite}
   physicalPostchecksTime+=stepDT;physicalPostchecksCount+=1
   guard observed.mappedGeometryValid else {throw Failure.geometry}
#if BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
   if meshDiagnosticMode == .mappedV3 {
    guard let snapshot=try body.holeV3CompleteSnapshot() else {throw Failure.geometry}
    lastCompleteSnapshot=snapshot
   }
#endif
   if meshDiagnosticMode == .disabled {
    acceptedMechanicalTime+=stepDT
    if permit.recordsRepairInterval {partitionAcceptedTime+=stepDT}
    if permit.recordsTailInterval {tailAcceptedTime+=stepDT}
   }
   recordDiagnosticStage("accepted")
   if meshDiagnosticMode != .disabled {
    guard !body.unpublishedHoleTelemetryOverflow else {throw Failure.telemetryResourceRefusal}
    acceptedMechanicalTime+=stepDT
   }
   if meshDiagnosticMode == .mappedV3 {completeSnapshotTime+=stepDT;completeSnapshotCount+=1}
   stepAccepted=true
   lastAccepted=observed
   return observed
  } catch {
   stopped=true
#if BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
   lastCompleteSnapshot=nil
#endif
   throw error
  }
 }
}
#endif
#endif

#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT && BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC && BALLOON_SELECTED_HOLE_RENDER_TRANSPORT_TESTS
// Append to the reviewed SelectedHoleUnpublishedDynamicsProbe.swift for this bounded
// native publication test only. Owners never escape the probe.
#if BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
extension SelectedHoleUnpublishedDynamicsProbe {
    func renderPublicationForValidation(sourceIdentity: String, mismatchedID: Bool = false, mismatchedShape: Bool = false, mismatchedReference: Bool = false) throws -> BalloonSnapshot {
        guard thread === Thread.current, !stopped, meshDiagnosticMode != .disabled else { throw Failure.stopped }
        let lambda = body.lambdaPerVertex().map { Float($0) }
        let display = body.regions.indices.map { body.lastValidatedSelectedDisplayShapeCoordinate(regionIndex: $0) }
        guard display.allSatisfy({ $0?.isFinite == true }) else { throw Failure.geometry }
        let nz = body.nozzle
        var nozzle = NozzleSnapshot(base: .zero, axis: SIMD2(0,-1), isTied: body.isTied, lipWidth: 0)
        if let nz {
            let knot = (body.positions[nz.knotA] + body.positions[nz.knotB]) * 0.5
            let lip = (body.positions[nz.lipA] + body.positions[nz.lipB]) * 0.5
            let axis = (lip - knot).normalized(or: Vector2(x: 0, y: -1))
            nozzle = .init(base: SIMD2(Float(knot.x),Float(knot.y)), axis: SIMD2(Float(axis.x),Float(axis.y)),
                isTied: body.isTied, lipWidth: Float(body.positions[nz.lipA].distance(to: body.positions[nz.lipB])))
        }
        let shape: BalloonShape = packet.geometry.content.family == .donut ? .donut : .treble
        var snapshot = BalloonSnapshot(id: 23, shape: shape, color: .ice, layer: .normal,
            vertices: body.positions.map { SIMD2(Float($0.x),Float($0.y)) },
            loopSizes: body.loopRanges.map { $0.count }, lambdaPerVertex: lambda,
            regionShape: display.map { Float($0!) }, nozzle: nozzle, contactNormals: [],
            isSelected: false, isGrabbed: false, isPinned: false, isAutoInflating: false,
            pressureDeltaPa: 0, totalMoles: gas.totalMoles, fillRatio: 1, dominantSpecies: .air,
            centroid: SIMD2(Float(body.centroid.x),Float(body.centroid.y)))
        snapshot.nonpersistablePhysicalReferenceIdentity = body.selectedGasReferenceIdentity
        if mismatchedReference { snapshot.nonpersistablePhysicalReferenceIdentity = "wrong-reference" }
        if mismatchedID { snapshot.id = 999 }
        if mismatchedShape { snapshot.shape = shape == .donut ? .treble : .donut }
        let published = try PhysicsWorld.attachSelectedHoleRenderPayloads(snapshots: [snapshot],
            owners: [(id: 23, body: body)], sourceIdentity: sourceIdentity)
        guard let result = published.first else { throw Failure.geometry }; return result
    }
    func renderStaleSnapshotForValidation(_ complete: SelectedHoleMappedMeshAdmissionV2.Snapshot,
                                          sourceIdentity: String) throws -> SelectedHoleRenderPayload {
        guard thread === Thread.current, !stopped else { throw Failure.stopped }
        return try body.renderSnapshotForValidation(complete, sourceIdentity: sourceIdentity)
    }
}
#endif

#endif

#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
extension SelectedHoleUnpublishedDynamicsPermit {
 static func worldFixture(owner:SoftBalloon,maximumSubsteps:Int)throws->SelectedHoleUnpublishedDynamicsPermit {
  try SelectedHoleUnpublishedDynamicsPermit(owner:owner,maximumSteps:maximumSubsteps)
 }
 func armWorldFixture(owner:SoftBalloon,dt:Double)throws {
  do {
   guard !worldFixtureStopped else {throw Failure.binding}
   let epoch=try owner.unpublishedHoleProbeEpoch(self)
   try arm(epoch:epoch,dt:dt)
  } catch {worldFixtureStopped=true;throw error}
 }
 func authorizeWorldFixtureMetadata(owner:SoftBalloon,epoch:Epoch)throws {
  guard !worldFixtureStopped,thread===Thread.current,self.owner==ObjectIdentifier(owner),
        !armed || consumed,let reference=owner.selectedGasReferenceIdentity,
        matches(owner:owner,incarnation:owner.provenanceIncarnation,reference:reference),
        try owner.unpublishedHoleProbeEpoch(self)==epoch else {worldFixtureStopped=true;throw Failure.binding}
 }
 func finishWorldFixture(success:Bool) {if !success {worldFixtureStopped=true};close()}
 func stopWorldFixture() {worldFixtureStopped=true;close()}
 func worldFixtureOffer(owner:ObjectIdentifier,policy:String)->DonutRuntimeCandidateOffer {
  let allowed = !worldFixtureStopped && thread===Thread.current && self.owner==owner && armed && consumed && usedSteps<=maximumSteps
  if !allowed {worldFixtureStopped=true}
  return .init(identifier:policy+"/step/"+String(usedSteps),refusal:allowed ? nil:"world_fixture_runtime_owner_epoch_thread")
 }
}
#endif

#else
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT
#if BALLOON_SELECTED_HOLE_UNPUBLISHED_DYNAMICS_PROBE
import Foundation

/// Immutable diagnostic schedule: exact r6 prefix, then ONE split nominal interval.
struct SelectedHoleDiagnosticSchedule {
 enum Failure:Error {case unsupportedSplit, exhausted, familyMismatch, command}
 enum TailMode:String,CaseIterable {case none, originalH, fixedSplit}
 let family:PreparedApprovedHoleGeometry.Family
 let split:Int
 let prefixSteps:Int
 let tailMode:TailMode
 static let nominalDT=1.0/240
 var repairedEndStep:Int {prefixSteps+split}
 var commandTailTicks:Int {family == .donut ? 1 : 5}
 var tailNominalTicks:Int {tailMode == .none ? 0 : commandTailTicks+12}
 var tailSubstepsPerTick:Int {tailMode == .fixedSplit ? split : 1}
 var tailSteps:Int {tailNominalTicks*tailSubstepsPerTick}
 var count:Int {repairedEndStep+tailSteps}
 var nominalEmptyBoundaryStep:Int {repairedEndStep+commandTailTicks*tailSubstepsPerTick}
 var telemetryRowLimit:Int {tailMode == .none ? 512 : 4096}
 init(family:PreparedApprovedHoleGeometry.Family,split:Int,tailMode:TailMode = .none) throws {
  guard [1,2,4,8].contains(split),tailMode == .none || [4,8].contains(split) else {throw Failure.unsupportedSplit}
  let h=Self.nominalDT/Double(split)
  guard Array(repeating:h,count:split).reduce(0,+)==Self.nominalDT,h*Double(split)==Self.nominalDT else {throw Failure.unsupportedSplit}
  self.family=family;self.split=split;self.tailMode=tailMode;prefixSteps=family == .donut ? 119 : 115
 }
 func duration(at index:Int) throws -> Double {
  guard index>=0,index<count else {throw Failure.exhausted}
  if index<prefixSteps {return Self.nominalDT}
  if index<repairedEndStep || tailMode == .fixedSplit {return Self.nominalDT/Double(split)}
  return Self.nominalDT
 }
}
struct SelectedHoleDiagnosticRow {
 let event:String
 let sequence:Int
 let attemptedStep:Int
 let dt:Double
 let values:[String:Double]
}

/// Compile-flag-only capability. No public initializer, archive, or World route.
final class SelectedHoleUnpublishedDynamicsPermit {
 enum Failure:Error {case binding,budget,reentry}
 struct Epoch:Equatable {let root:ObjectIdentifier;let generation:UInt64;let revision:UInt64}
 private let owner:ObjectIdentifier
 private let incarnation:UUID
 private let reference:String
 private let thread:Thread
 private let maximumSteps:Int
 private let schedule:SelectedHoleDiagnosticSchedule?
 private var armedDT:Double?
 private let fixedDiagnosticTelemetry:Bool
 var recordsTargetTelemetry:Bool {armed && (fixedDiagnosticTelemetry || schedule.map {usedSteps>$0.prefixSteps} == true)}
 var recordsRepairInterval:Bool {armed && schedule.map {usedSteps>$0.prefixSteps && usedSteps<=$0.repairedEndStep} == true}
 var recordsTailInterval:Bool {armed && schedule.map {usedSteps>$0.repairedEndStep} == true}
 var diagnosticRowLimit:Int {fixedDiagnosticTelemetry ? 32768 : (schedule?.telemetryRowLimit ?? 512)}
 var diagnosticAttempt:Int {usedSteps}
 var diagnosticDT:Double {armedDT ?? 0}
 private var usedSteps=0
 private var armed=false
 private var consumed=false
 private var epoch:Epoch?
 fileprivate init(owner:SoftBalloon,maximumSteps:Int,schedule:SelectedHoleDiagnosticSchedule? = nil,fixedDiagnosticTelemetry:Bool = false) throws {
  guard (1...4096).contains(maximumSteps),let reference=owner.selectedGasReferenceIdentity,
        owner.selectedHoleMaterialIdentity != nil,owner.provenanceCommittedGeneration>0 else {throw Failure.binding}
  guard schedule == nil || schedule!.count == maximumSteps else {throw Failure.binding}
  self.schedule=schedule;self.fixedDiagnosticTelemetry=fixedDiagnosticTelemetry
  self.owner=ObjectIdentifier(owner);incarnation=owner.provenanceIncarnation;self.reference=reference
  thread=Thread.current;self.maximumSteps=maximumSteps
 }
 func matches(owner:SoftBalloon,incarnation:UUID,reference:String)->Bool {
  self.owner==ObjectIdentifier(owner) && self.incarnation==incarnation && self.reference==reference && thread===Thread.current
 }
 fileprivate func checkAvailable() throws {
  guard thread===Thread.current,!armed else {throw Failure.reentry}
  guard usedSteps<maximumSteps else {throw Failure.budget}
 }
 fileprivate func nextDuration() throws -> Double {
  try checkAvailable()
  return try schedule?.duration(at:usedSteps) ?? (1.0/240)
 }
 fileprivate func arm(epoch:Epoch,dt:Double) throws {
  guard thread===Thread.current,!armed else {throw Failure.reentry}
  guard usedSteps<maximumSteps else {throw Failure.budget}
  let expected=try schedule?.duration(at:usedSteps) ?? (1.0/240)
  guard dt.isFinite,dt>0,dt.bitPattern==expected.bitPattern else {throw Failure.binding}
  usedSteps+=1;self.epoch=epoch;armedDT=dt;armed=true;consumed=false
 }
 fileprivate func close() {armed=false;epoch=nil;armedDT=nil}
 func consume(owner:SoftBalloon,incarnation:UUID,reference:String,epoch:Epoch,dt:Double) throws {
  guard matches(owner:owner,incarnation:incarnation,reference:reference),armed,!consumed,
        self.epoch==epoch,dt.isFinite,dt>0,armedDT?.bitPattern==dt.bitPattern else {throw Failure.binding}
  guard usedSteps<=maximumSteps else {throw Failure.budget}
  consumed=true
 }
}

/// Owns a fresh unpublished pair; callers receive copied observations, never owners.
/// A failed step ends this probe. No repair/retry, world registration or archive path.
final class SelectedHoleUnpublishedDynamicsProbe {
 enum MeshDiagnosticMode {case disabled, tracedV1, mappedV3}
 private let meshDiagnosticMode:MeshDiagnosticMode
 private var bodyReturnedTime=0.0
 private var physicalPostchecksTime=0.0
 private var completeSnapshotTime=0.0
 private var gasReturnedCount=0,bodyReturnedCount=0,physicalPostchecksCount=0,completeSnapshotCount=0
#if BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
 private var lastCompleteSnapshot:SelectedHoleMappedMeshAdmissionV2.Snapshot?
 func mappedSnapshot() throws -> SelectedHoleMappedMeshAdmissionV2.Snapshot? {
  guard thread===Thread.current,!stopped else {throw Failure.stopped}
  return lastCompleteSnapshot
 }
 func physicalDigest() throws -> String {
  guard thread===Thread.current else {throw Failure.stopped}
  return try body.holeV3PhysicalDigest()
 }
 func mappedReadback() throws -> HoleV2Readback {
  guard thread===Thread.current,!stopped,meshDiagnosticMode == .mappedV3 else {throw Failure.stopped}
  return try body.copyHoleV2Readback()
 }
 func lastAdmissionInput(selected:Bool = false) throws -> SoftBalloon.HoleV3AdmissionInput? {
  guard thread===Thread.current else {throw Failure.stopped}
  return try body.holeV3AdmissionInputCopy(selected:selected)
 }
 func admissionTrace() throws -> [SoftBalloon.HoleV3AdmissionRow] {
  guard thread===Thread.current else {throw Failure.stopped}
  return try body.holeV3TraceCopy()
 }
#endif
 func publicationProgress() throws -> (gasCount:Int,bodyCount:Int,physicalCount:Int,snapshotCount:Int,bodyReturned:Double,physicalPostchecks:Double,completeSnapshots:Double) {
  guard thread===Thread.current else {throw Failure.stopped}
  return (gasReturnedCount,bodyReturnedCount,physicalPostchecksCount,completeSnapshotCount,bodyReturnedTime,physicalPostchecksTime,completeSnapshotTime)
 }

 enum Failure:Error {case stopped,observationHook,telemetryResourceRefusal,nonfinite,geometry,physicalGuardChanged}
 struct FailureObservation {
  let accepted=false
  let attemptedPositions:[Vector2];let attemptedVelocities:[Vector2]
  let currentRootGeneration:UInt64;let lastAcceptedGeneration:UInt64?
  let currentMoles:Double;let pendingMoles:Double;let stages:[String]
 }
 struct Observation {
  let accepted=true
  let steps:Int
  let positions:[Vector2]
  let velocities:[Vector2]
  let stages:[String]
  let generation:UInt64
  let moles:Double
  let pendingMoles:Double
  let bodyArea:Double
  let terminalArea:Double
  let maximumCapRatio:Double
  let mappedGeometryValid:Bool
  let referenceIdentity:String
  let filterCalls:Int
  let filterCertified:Int
  let filterProtectedAreaCount:Int?
 }
 struct Configuration {
  let environment:GasEnvironment;let settings:PhysicsSettings;let options:SolverOptions
  let localSoftness:Double;let dt:Double;let maximumSteps:Int;let sourceIdentity:String
 }
 private let schedule:SelectedHoleDiagnosticSchedule?
 private var rampIssued=false
 private var gasAdvancedTime=0.0
 private var acceptedMechanicalTime=0.0
 private var partitionGasTime=0.0
 private var partitionAcceptedTime=0.0
 private var tailGasTime=0.0
 private var tailAcceptedTime=0.0
 private let stepLimit:Int
 var configuration:Configuration {Configuration(environment:environment,settings:settings,options:options,localSoftness:50,dt:Self.dt,maximumSteps:stepLimit,sourceIdentity:packet.geometry.referenceIdentity)}
 private let body:SoftBalloon
 private let gas:GasNetwork
 private let packet:SelectedHoleBirthPreparation
 private let permit:SelectedHoleUnpublishedDynamicsPermit
 private let environment:GasEnvironment
 private let settings:PhysicsSettings
 private let options:SolverOptions
 private let thread=Thread.current
 private var stopped=false
 private var completedSteps=0
 private var lastStages=[String]()
 private var lastAccepted:Observation?
 static let version="selected-hole-unpublished-fixed-step-probe/1"
 static let dt=1.0/240
 private static func requirePhysicalGuards() throws {
  guard ContactSolver.selfCCDEnabled,SoftBalloon.neckWidthClampEnabled,SoftBalloon.knotBeyondClampEnabled,
        SoftBalloon.nozzleTargetSqueezeCapEnabled,SoftBalloon.foldSelfIntersectionMinRing==3 else {throw Failure.physicalGuardChanged}
 }
 /// Common-material recipe remains local softness50; no unreviewed mutable recipe controls.
 init(packet:SelectedHoleBirthPreparation,maximumSteps:Int,schedule:SelectedHoleDiagnosticSchedule? = nil,meshDiagnosticMode:MeshDiagnosticMode = .disabled,captureAdmissionOrdinal:Int? = nil) throws {
  try Self.requirePhysicalGuards()
  self.meshDiagnosticMode=meshDiagnosticMode
  guard meshDiagnosticMode == .disabled || (schedule == nil && maximumSteps == 133) else {throw Failure.physicalGuardChanged}
#if !BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
  guard meshDiagnosticMode == .disabled else {throw Failure.physicalGuardChanged}
#endif
  guard schedule == nil || (schedule!.family==packet.geometry.content.family && schedule!.count==maximumSteps) else {throw SelectedHoleDiagnosticSchedule.Failure.familyMismatch}
  self.schedule=schedule
  self.packet=packet;stepLimit=maximumSteps
  var settings=PhysicsSettings();settings.gravity=0;settings.softness=50
  settings.skinLeakEnabled=false;settings.nozzleLeakEnabled=false;settings.overInflationRecoverySlider=0
  settings.majorChangeTransitionDuration=0.5;self.settings=settings
  environment = .make(medium:.air,pressure:PhysicsConstants.standardAtmosphere,gravity:0)
  var o=SolverOptions();o.shapeMatchingBeta=SoftnessMapping.shapeMatchingBeta(50);o.tensionScale=SoftnessMapping.tensionScale(50)
  o.gravityEnabled=false;o.buoyancyEnabled=false;o.velocityRetentionPerSecond=0.4
  o.maxAreaCorrection=PhysicsWorld.maxAreaCorrectionPerSubstep;o.membraneBendingScale=PhysicsWorld.membraneBendingScale
  o.dragAngularClamp=PhysicsWorld.dragAngularClamp;o.throatTargetSmoothing=PhysicsWorld.throatTargetSmoothing
  o.throatPressureDeadband=PhysicsWorld.throatPressureDeadband;o.throatFollowsChamberInflation=PhysicsWorld.throatFollowsChamberInflation
  o.vibrationDamping=PhysicsWorld.vibrationDamping;o.contourCirculationDamping=PhysicsWorld.contourCirculationDamping
  o.vibrationDampingTau=PhysicsWorld.vibrationDampingTau;o.maxBendingCorrection=PhysicsWorld.maxBendingCorrection
  o.membraneIterations=PhysicsWorld.membraneIterations;o.maxVertexSpeed=PhysicsWorld.maxVertexSpeed
  o.maxEdgeStretch=PhysicsWorld.maxEdgeStretch;o.membraneSolver=PhysicsWorld.membraneSolver
  o.implicitMaxStride=PhysicsWorld.implicitMaxStride;o.removeShapeMatchingSpin=true
  o.membraneRelax=PhysicsWorld.membraneRelax;o.membraneTransport=PhysicsWorld.membraneTransport
  options=o
  let pair=try packet.makeInstalledUnpublishedBirth();body=pair.0;gas=pair.1
#if BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
  if meshDiagnosticMode != .disabled {
   let inventory=pair.1
   try body.installHoleV3Diagnostic(prepared:packet.geometry,enableMappedMesh:meshDiagnosticMode == .mappedV3,
    captureOrdinal:captureAdmissionOrdinal,stocks:{[weak inventory] in guard let inventory else {return nil};return (inventory.totalMoles,inventory.pendingMoles)})
  }
#endif
  try body.prepareSelectedGasReferenceBirth(env:environment,options:options)
  try body.sealColdProvenance(reason:Self.version)
  permit=try SelectedHoleUnpublishedDynamicsPermit(owner:body,maximumSteps:maximumSteps,schedule:schedule,fixedDiagnosticTelemetry:meshDiagnosticMode != .disabled)
  try body.installUnpublishedHoleDynamicsPermit(permit)
  lastAccepted=try captureAcceptedObservation(requireComplete:false)
 }
 func ramp(to target:GasNetwork.GasTarget) throws {
  guard !stopped,thread===Thread.current else {throw Failure.stopped}
  do {
   try permit.checkAvailable()
   if schedule != nil || meshDiagnosticMode != .disabled {
    guard completedSteps==1,!rampIssued,target == .empty else {throw SelectedHoleDiagnosticSchedule.Failure.command}
   }
   rampIssued=true
   gas.rampTotal(to:target,species:.air,duration:0.5,env:environment)
   try gas.checkSelectedDryAdmission()
  } catch {stopped=true;throw error}
 }
 func lastAcceptedObservation() throws -> Observation {
  guard thread===Thread.current,let lastAccepted else {throw Failure.stopped}
  return lastAccepted
 }
 func failureDiagnostics() throws -> FailureObservation? {
  guard thread===Thread.current else {throw Failure.stopped}
  guard stopped else {return nil}
  return FailureObservation(attemptedPositions:body.positions,attemptedVelocities:body.velocities,
   currentRootGeneration:body.provenanceCommittedGeneration,lastAcceptedGeneration:lastAccepted?.generation,
   currentMoles:gas.totalMoles,pendingMoles:gas.pendingMoles,stages:lastStages)
 }
 private func captureAcceptedObservation(requireComplete:Bool = true) throws -> Observation {
  guard thread===Thread.current else {throw Failure.stopped}
  _=try body.unpublishedHoleProbeEpoch(permit)
  var valid=false
#if BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
  if meshDiagnosticMode == .mappedV3 {
   if requireComplete {
    guard let snapshot=try body.holeV3CompleteSnapshot() else {throw Failure.geometry}
    lastCompleteSnapshot=snapshot;valid=true
   } else {valid = try body.holeV3Geometry() != nil} // Explicit geometry-only birth, no cache invention.
  } else if case .geometry = packet.geometry.validateFinalBoundary(body.positions) {valid=true}
#else
  if case .geometry = packet.geometry.validateFinalBoundary(body.positions) {valid=true}
#endif
  let ratio=body.positions.indices.map{i in body.positions[i].distance(to:body.positions[body.nextVertex[i]])/(body.law.lambdaMax*body.restEdgeLengths[i]*0.999)}.max() ?? .nan
  return Observation(steps:completedSteps,positions:body.positions,velocities:body.velocities,stages:lastStages,
   generation:body.provenanceCommittedGeneration,moles:gas.totalMoles,pendingMoles:gas.pendingMoles,
   bodyArea:body.regions[0].signedBoundaryArea(in:body.positions),terminalArea:body.regions[1].signedBoundaryArea(in:body.positions),
   maximumCapRatio:ratio,mappedGeometryValid:valid,referenceIdentity:body.selectedGasReferenceIdentity ?? "missing",
   filterCalls:body.selectedPassiveFilterCalls,filterCertified:body.selectedPassiveFilterCertified,
   filterProtectedAreaCount:body.selectedPassiveFilterLastReceipt?.protectedAreaCount)
 }
 func diagnosticTelemetry() throws -> (rows:[SelectedHoleDiagnosticRow],overflow:Bool,gasAdvancedTime:Double,acceptedMechanicalTime:Double,partitionGasTime:Double,partitionAcceptedTime:Double,tailGasTime:Double,tailAcceptedTime:Double) {
  guard thread===Thread.current else {throw Failure.stopped}
  return (body.unpublishedHoleTelemetry,body.unpublishedHoleTelemetryOverflow,gasAdvancedTime,acceptedMechanicalTime,partitionGasTime,partitionAcceptedTime,tailGasTime,tailAcceptedTime)
 }
 private func recordDiagnosticStage(_ name:String) {
  guard permit.recordsTargetTelemetry else {return}
  let c=packet.geometry.content
  let q=HoleGeometryKernel.map(body.positions,mapping:c.mapping,float:false)
  let f=HoleGeometryKernel.map(body.positions,mapping:c.mapping,float:true)
  let qa=c.mapping.triangles.map {HoleGeometryKernel.determinant(q,$0)}
  let fa=c.mapping.triangles.map {HoleGeometryKernel.determinant(f,$0)}
  let face=c.family == .donut ? 6 : 2419
  let invalidFaceIDs=qa.indices.filter {!qa[$0].isFinite || !fa[$0].isFinite || qa[$0]<=PreparedApprovedHoleGeometry.areaTolerance || fa[$0]<=PreparedApprovedHoleGeometry.areaTolerance}
  var v:[String:Double]=["gasMoles":gas.totalMoles,"pendingMoles":gas.pendingMoles,
   "gasAdvancedTime":gasAdvancedTime,"acceptedMechanicalTime":acceptedMechanicalTime,
   "generation":Double(body.provenanceCommittedGeneration),
   "bodyActualArea":body.regions[0].signedBoundaryArea(in:body.positions),
   "terminalActualArea":body.regions[1].signedBoundaryArea(in:body.positions),
   "meshMinDouble":qa.min() ?? .nan,"meshMinFloat":fa.min() ?? .nan,
   "focalFaceDouble":qa[face],"focalFaceFloat":fa[face],
   "invalidFaceCount":Double(zip(qa,fa).filter {!$0.isFinite || !$1.isFinite || $0<=PreparedApprovedHoleGeometry.areaTolerance || $1<=PreparedApprovedHoleGeometry.areaTolerance}.count),
   "lastBodySolveSequence":Double(body.unpublishedHoleLastBodySolveSequence),
   "lastTerminalSolveSequence":Double(body.unpublishedHoleLastTerminalSolveSequence)]
  v["minimumDoubleFaceID"]=qa.indices.min {qa[$0]<qa[$1]}.map {Double($0)}
  v["minimumFloatFaceID"]=fa.indices.min {fa[$0]<fa[$1]}.map {Double($0)}
  for (slot,id) in invalidFaceIDs.enumerated() {v["invalidFaceID"+String(slot)]=Double(id)}
  v["bodySolveSequenceKnown"]=body.unpublishedHoleLastBodySolveSequence>=0 ? 1 : 0
  v["terminalSolveSequenceKnown"]=body.unpublishedHoleLastTerminalSolveSequence>=0 ? 1 : 0
  v["cachedTargetsMayPrecedeCurrentPose"]=1
  v["partitionGasTime"]=partitionGasTime
  v["partitionAcceptedTime"]=partitionAcceptedTime
  v["tailGasTime"]=tailGasTime
  v["tailAcceptedTime"]=tailAcceptedTime
  v["isRepairInterval"]=permit.recordsRepairInterval ? 1 : 0
  v["isTailInterval"]=permit.recordsTailInterval ? 1 : 0
  v["bodyCachedTargetArea"]=body.regions[0].targetArea
  v["terminalCachedTargetArea"]=body.regions[1].targetArea
  v["terminalImposedPressure"]=body.regions[1].imposedPressure
  v["terminalPressureReference"]=body.regions[1].targetPressureReference
  v["maximumCapRatio"]=body.positions.indices.map {i in body.positions[i].distance(to:body.positions[body.nextVertex[i]])/(body.law.lambdaMax*body.restEdgeLengths[i]*0.999)}.max()
  let domainCycles=[(Array(0..<c.loops[0].count),[c.bodyHole]),(c.bodyOuter,[c.bodyHole]),(c.nozzleMembers,[])]
  for (domainIndex,cycles) in domainCycles.enumerated() {
   for (precision,positions) in [("Double",body.positions),("Float",Array(f.prefix(body.positions.count)))] {
    do {let domain=try OrientedBoundaryDomain(outer:cycles.0,holes:cycles.1);try domain.validate(in:positions,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance);v["boundary\(domainIndex)Valid"+precision]=1}
    catch {v["boundary\(domainIndex)Valid"+precision]=0}
   }
  }
  v["maximumSpeed"]=body.velocities.map {$0.length}.max()
  body.recordUnpublishedHoleTelemetry("stage:"+name,values:v)
 }
 func step() throws -> Observation {
  guard !stopped,thread===Thread.current else {throw Failure.stopped}
  do {
   try Self.requirePhysicalGuards();try permit.checkAvailable()
   if schedule != nil || meshDiagnosticMode != .disabled,completedSteps>0,!rampIssued {throw SelectedHoleDiagnosticSchedule.Failure.command}
   let stepDT=try permit.nextDuration()
   guard SoftBalloon.diagnosticStageHook==nil else {throw Failure.observationHook}
   let epoch=try body.unpublishedHoleProbeEpoch(permit)
   try permit.arm(epoch:epoch,dt:stepDT) // Debit before any inventory update.
   lastStages=[]
   SoftBalloon.diagnosticStageHook = { [weak self] name,owner in
    guard let self,owner===self.body else {return};self.lastStages.append(name);self.recordDiagnosticStage(name)
   }
   var stepAccepted=false
   defer {if !stepAccepted {recordDiagnosticStage("refused-before-close")};SoftBalloon.diagnosticStageHook=nil;permit.close()}
   recordDiagnosticStage("before-gas")
   try gas.updateChecked(dt:stepDT,env:environment,settings:settings,tensionScale:options.tensionScale,nozzleOpen:!body.isTied)
   gasAdvancedTime+=stepDT;gasReturnedCount+=1
   if permit.recordsRepairInterval {partitionGasTime+=stepDT}
   if permit.recordsTailInterval {tailGasTime+=stepDT}
   lastStages.append("gas-update");recordDiagnosticStage("after-gas")
   try body.substep(dt:stepDT,env:environment,options:options)
   bodyReturnedTime+=stepDT;bodyReturnedCount+=1
   try body.checkSelectedGasReference();try gas.checkSelectedDryAdmission()
   if meshDiagnosticMode != .disabled,body.unpublishedHoleTelemetryOverflow {throw Failure.telemetryResourceRefusal}
   completedSteps+=1
   let observed=try captureAcceptedObservation(requireComplete:false)
   guard observed.positions.allSatisfy({$0.x.isFinite && $0.y.isFinite}),observed.velocities.allSatisfy({$0.x.isFinite && $0.y.isFinite}),observed.maximumCapRatio<=1,gas.totalLiquidVolume==0 else {throw Failure.nonfinite}
   physicalPostchecksTime+=stepDT;physicalPostchecksCount+=1
   guard observed.mappedGeometryValid else {throw Failure.geometry}
#if BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
   if meshDiagnosticMode == .mappedV3 {
    guard let snapshot=try body.holeV3CompleteSnapshot() else {throw Failure.geometry}
    lastCompleteSnapshot=snapshot
   }
#endif
   if meshDiagnosticMode == .disabled {
    acceptedMechanicalTime+=stepDT
    if permit.recordsRepairInterval {partitionAcceptedTime+=stepDT}
    if permit.recordsTailInterval {tailAcceptedTime+=stepDT}
   }
   recordDiagnosticStage("accepted")
   if meshDiagnosticMode != .disabled {
    guard !body.unpublishedHoleTelemetryOverflow else {throw Failure.telemetryResourceRefusal}
    acceptedMechanicalTime+=stepDT
   }
   if meshDiagnosticMode == .mappedV3 {completeSnapshotTime+=stepDT;completeSnapshotCount+=1}
   stepAccepted=true
   lastAccepted=observed
   return observed
  } catch {
   stopped=true
#if BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
   lastCompleteSnapshot=nil
#endif
   throw error
  }
 }
}
#endif
#endif

#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT && BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC && BALLOON_SELECTED_HOLE_RENDER_TRANSPORT_TESTS
// Append to the reviewed SelectedHoleUnpublishedDynamicsProbe.swift for this bounded
// native publication test only. Owners never escape the probe.
#if BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
extension SelectedHoleUnpublishedDynamicsProbe {
    func renderPublicationForValidation(sourceIdentity: String, mismatchedID: Bool = false, mismatchedShape: Bool = false, mismatchedReference: Bool = false) throws -> BalloonSnapshot {
        guard thread === Thread.current, !stopped, meshDiagnosticMode != .disabled else { throw Failure.stopped }
        let lambda = body.lambdaPerVertex().map { Float($0) }
        let display = body.regions.indices.map { body.lastValidatedSelectedDisplayShapeCoordinate(regionIndex: $0) }
        guard display.allSatisfy({ $0?.isFinite == true }) else { throw Failure.geometry }
        let nz = body.nozzle
        var nozzle = NozzleSnapshot(base: .zero, axis: SIMD2(0,-1), isTied: body.isTied, lipWidth: 0)
        if let nz {
            let knot = (body.positions[nz.knotA] + body.positions[nz.knotB]) * 0.5
            let lip = (body.positions[nz.lipA] + body.positions[nz.lipB]) * 0.5
            let axis = (lip - knot).normalized(or: Vector2(x: 0, y: -1))
            nozzle = .init(base: SIMD2(Float(knot.x),Float(knot.y)), axis: SIMD2(Float(axis.x),Float(axis.y)),
                isTied: body.isTied, lipWidth: Float(body.positions[nz.lipA].distance(to: body.positions[nz.lipB])))
        }
        let shape: BalloonShape = packet.geometry.content.family == .donut ? .donut : .treble
        var snapshot = BalloonSnapshot(id: 23, shape: shape, color: .ice, layer: .normal,
            vertices: body.positions.map { SIMD2(Float($0.x),Float($0.y)) },
            loopSizes: body.loopRanges.map { $0.count }, lambdaPerVertex: lambda,
            regionShape: display.map { Float($0!) }, nozzle: nozzle, contactNormals: [],
            isSelected: false, isGrabbed: false, isPinned: false, isAutoInflating: false,
            pressureDeltaPa: 0, totalMoles: gas.totalMoles, fillRatio: 1, dominantSpecies: .air,
            centroid: SIMD2(Float(body.centroid.x),Float(body.centroid.y)))
        snapshot.nonpersistablePhysicalReferenceIdentity = body.selectedGasReferenceIdentity
        if mismatchedReference { snapshot.nonpersistablePhysicalReferenceIdentity = "wrong-reference" }
        if mismatchedID { snapshot.id = 999 }
        if mismatchedShape { snapshot.shape = shape == .donut ? .treble : .donut }
        let published = try PhysicsWorld.attachSelectedHoleRenderPayloads(snapshots: [snapshot],
            owners: [(id: 23, body: body)], sourceIdentity: sourceIdentity)
        guard let result = published.first else { throw Failure.geometry }; return result
    }
    func renderStaleSnapshotForValidation(_ complete: SelectedHoleMappedMeshAdmissionV2.Snapshot,
                                          sourceIdentity: String) throws -> SelectedHoleRenderPayload {
        guard thread === Thread.current, !stopped else { throw Failure.stopped }
        return try body.renderSnapshotForValidation(complete, sourceIdentity: sourceIdentity)
    }
}
#endif

#endif

#endif
