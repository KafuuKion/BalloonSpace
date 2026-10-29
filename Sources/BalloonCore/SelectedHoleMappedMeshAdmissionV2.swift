#if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT
// Diagnostic compatibility name only: the owner/probe/cache implementation is unchanged.
// This build selects frozen V5 geometry only; NOT_VISUALLY_ACCEPTED; owner methods are unchanged.
typealias SelectedHoleMappedMeshV2 = SelectedHoleMappedMeshV5
import Foundation
// Same counted-string digest utility previously supplied by the V4 leaf.
extension SelectedHoleMappedMeshV5 {
 static func digest(_ parts:[String])->String {var e=Encoding();e.string("hole-v2-counted-be-bits/1");e.u(UInt64(parts.count));for s in parts {e.string(s)};return e.hash}
}
#if HOLE_V2_LEAF
@testable import BalloonCore
#endif
/// The eventual owner accessor must copy existing caches only; no refresh/target solve.
protocol HoleV2ReadbackSource:AnyObject {func copyHoleV2Readback()throws->HoleV2Readback}
struct HoleV2Readback:Equatable {
 let incarnation:UUID,revision:UInt64,root:ObjectIdentifier
 let material:String
 let committedMeshDigest:String?
 let positions:[Vector2],boundaryLambda:[Float],displayShapes:[Float]
 let lambdaMax:Float
}
struct SelectedHoleMappedMeshAdmissionV2 {
 enum Failure:Error {case identity,stale,incomplete}
 struct GeometryReceipt {
  fileprivate let owner:ObjectIdentifier,incarnation:UUID,from:UInt64,to:UInt64,material:String
  #if BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2
  let geometry:SelectedHoleAdmittedGeometry
  #else
  let geometry:SelectedHoleMappedMeshV2.Geometry
  #endif
 }
 struct CommittedGeometryReceipt {fileprivate let geometryReceipt:GeometryReceipt;fileprivate let root:ObjectIdentifier}
 struct Snapshot {
  fileprivate let owner:ObjectIdentifier,incarnation:UUID,revision:UInt64,root:ObjectIdentifier,material:String
  #if BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2
  let geometry:SelectedHoleAdmittedGeometry
  #else
  let geometry:SelectedHoleMappedMeshV2.Geometry
  #endif
  #if BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2
  let attributes:SelectedHoleAdmittedAttributes
  #else
  let attributes:SelectedHoleMappedMeshV2.Attributes
  #endif
  let readbackDigest:String
 }
 let realizer:SelectedHoleMappedMeshV2
 #if BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2
 let chartRealizer:SelectedHoleIndependentChartRealizer?
 let chartConsumer:SelectedHoleChartConsumerCapability?
 var admittedPolicy:String {chartRealizer?.identity ?? realizer.policy.identity}
 #else
 var admittedPolicy:String {realizer.policy.identity}
 #endif
 let material:String
 #if BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2
 init(prepared:PreparedApprovedHoleGeometry,material:String,chartConsumer:SelectedHoleChartConsumerCapability?=nil)throws {
  guard !material.isEmpty else{throw Failure.identity};realizer=try .init(prepared);self.material=material
  self.chartConsumer=chartConsumer
  if let consumer=chartConsumer {
   var supported=consumer == .diagnosticRawCPU
   #if BALLOON_SELECTED_HOLE_CHART_METAL_APP_DIAGNOSTIC_V1
   supported = supported || consumer == .diagnosticMetalPermittedV2
   #endif
   guard supported,prepared.content.family.rawValue=="donut" else{throw SelectedHoleChartConsumerFailure.incompatibleConsumer};chartRealizer=try .init(prepared)
  }else{chartRealizer=nil}
 }
 #else
 init(prepared:PreparedApprovedHoleGeometry,material:String)throws {guard !material.isEmpty else {throw Failure.identity};realizer=try .init(prepared);self.material=material}
 #endif
 func verify(_ pose:[Vector2],owner:AnyObject,incarnation:UUID,from:UInt64,to:UInt64)throws->GeometryReceipt {
  guard to==from || (from<UInt64.max && to==from+1) else {throw Failure.identity}
  #if BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2
  let geometry:SelectedHoleAdmittedGeometry
  if let chart=chartRealizer {geometry = .chart(try chart.realizeChart(pose))}else{geometry = .legacy(try realizer.realize(pose))}
  return .init(owner:ObjectIdentifier(owner),incarnation:incarnation,from:from,to:to,material:material,geometry:geometry)
  #else
  return .init(owner:ObjectIdentifier(owner),incarnation:incarnation,from:from,to:to,material:material,geometry:try realizer.realize(pose))
  #endif
 }
 func authorize(_ r:GeometryReceipt,pose:[Vector2],owner:AnyObject,incarnation:UUID,revision:UInt64,committed:Bool)throws {
  guard r.owner==ObjectIdentifier(owner),r.incarnation==incarnation,(committed ? r.to:r.from)==revision,r.material==material,r.geometry.reference==realizer.prepared.referenceIdentity,r.geometry.policy==admittedPolicy,Self.bits(pose)==Self.bits(r.geometry.boundary) else {throw Failure.stale}
 }
 private static func bits(_ p:[Vector2])->[UInt64] {p.flatMap{[$0.x.bitPattern,$0.y.bitPattern]}}
 private static func readbackBits(_ r:HoleV2Readback)->String {
  var e=SelectedHoleMappedMeshV2.Encoding();e.string("hole-v2-readback-counted-be-bits/1");e.string(r.incarnation.uuidString);e.u(r.revision);e.u(UInt64(UInt(bitPattern:r.root)));e.string(r.material);e.string(r.committedMeshDigest ?? "missing");e.points(r.positions);e.floats(r.boundaryLambda);e.floats(r.displayShapes);e.u(UInt64(r.lambdaMax.bitPattern));return e.hash
 }
 /// Requires the source to expose the digest actually paired with its committed coverage root.
 /// SoftBalloon conformance/commit binding is intentionally not implemented in this pure leaf.
 func committed(_ r:GeometryReceipt,source:HoleV2ReadbackSource)throws->CommittedGeometryReceipt {
  let state=try source.copyHoleV2Readback()
  try authorize(r,pose:state.positions,owner:source,incarnation:state.incarnation,revision:state.revision,committed:true)
  guard state.material==material,state.committedMeshDigest==r.geometry.digest else {throw Failure.stale}
  return .init(geometryReceipt:r,root:state.root)
 }
 func finalize(_ committed:CommittedGeometryReceipt,source:HoleV2ReadbackSource)throws->Snapshot {
  let r=committed.geometryReceipt
  let before=try source.copyHoleV2Readback()
  guard before.root==committed.root,before.committedMeshDigest==r.geometry.digest else {throw Failure.stale}
  try authorize(r,pose:before.positions,owner:source,incarnation:before.incarnation,revision:before.revision,committed:true)
  guard before.material==material else {throw Failure.identity}
  #if BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2
  let a:SelectedHoleAdmittedAttributes
  switch r.geometry {
  case .legacy(let g):a = .init(try realizer.attributes(g,boundaryLambda:before.boundaryLambda,displayShapes:before.displayShapes,lambdaMax:before.lambdaMax))
  case .chart(let g):guard let chart=chartRealizer else{throw Failure.identity};a = .init(try chart.logicalAttributes(g,boundaryLambda:before.boundaryLambda,displayShapes:before.displayShapes,lambdaMax:before.lambdaMax))
  }
  #else
  let a=try realizer.attributes(r.geometry,boundaryLambda:before.boundaryLambda,displayShapes:before.displayShapes,lambdaMax:before.lambdaMax)
  #endif
  let after=try source.copyHoleV2Readback()
  guard Self.readbackBits(before)==Self.readbackBits(after) else {throw Failure.stale}
  return .init(owner:ObjectIdentifier(source),incarnation:before.incarnation,revision:before.revision,root:before.root,material:material,geometry:r.geometry,attributes:a,readbackDigest:SelectedHoleMappedMeshV2.digest([Self.readbackBits(before),r.geometry.digest,a.digest]))
 }
 func authorize(_ s:Snapshot,source:HoleV2ReadbackSource)throws {
  let r=try source.copyHoleV2Readback()
  guard s.owner==ObjectIdentifier(source),s.incarnation==r.incarnation,s.revision==r.revision,s.root==r.root,s.material==material,r.material==material,s.geometry.reference==realizer.prepared.referenceIdentity,s.geometry.policy==admittedPolicy,
   s.readbackDigest==SelectedHoleMappedMeshV2.digest([Self.readbackBits(r),s.geometry.digest,s.attributes.digest]) else {throw Failure.stale}
 }
}
#endif

#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT && BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
// Append to SelectedHoleMappedMeshAdmissionV2.swift in the reviewed mapped-owner composition.
// Same-file placement is required for fileprivate committed identity fields.
extension SelectedHoleMappedMeshAdmissionV2 {
    func renderPayload(_ snapshot: Snapshot, source: HoleV2ReadbackSource,
                       balloonID: BalloonID, shape: String, sourceIdentity: String,
                       loopSizes: [Int]) throws -> SelectedHoleRenderPayload {
        try authorize(snapshot, source: source)
        guard shape == realizer.prepared.content.family.rawValue,
              sourceIdentity == SelectedHoleRenderBuildIdentity.sourceIdentity else {
            throw SelectedHoleRenderPayload.Failure.identity
        }
        #if BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2
        let geometry = try snapshot.geometry.requireLegacy(), attributes = snapshot.attributes
        #else
        let geometry = snapshot.geometry, attributes = snapshot.attributes
        #endif
        let binding = SelectedHoleRenderPayload.Binding(balloonID: balloonID, shape: shape,
            incarnation: snapshot.incarnation, revision: snapshot.revision,
            committedRoot: String(UInt(bitPattern: snapshot.root)), sourceIdentity: sourceIdentity,
            atlasIdentity: realizer.prepared.preparationReceipt.resourceSHA256,
            referenceIdentity: geometry.reference, policyIdentity: geometry.policy,
            materialIdentity: snapshot.material, geometryDigest: geometry.digest,
            attributeDigest: attributes.digest, readbackDigest: snapshot.readbackDigest)
        var indices = [UInt32]()
        for triangle in geometry.triangles {
            guard triangle.count == 3 else { throw SelectedHoleRenderPayload.Failure.index }
            for index in triangle {
                guard let value = UInt32(exactly: index) else { throw SelectedHoleRenderPayload.Failure.index }
                indices.append(value)
            }
        }
        var payload = try SelectedHoleRenderPayload(binding: binding,
            physicalBoundary: geometry.boundary.map { SIMD2(Float($0.x), Float($0.y)) },
            loopSizes: loopSizes,
            worldFloat: geometry.worldFloat.map { SIMD2(Float($0.x), Float($0.y)) },
            uvFloat: geometry.uvFloat.map { SIMD2(Float($0.x), Float($0.y)) }, indices: indices,
            lambda: attributes.lambda, regionShape: attributes.regionShape,
            boundaryDistance: attributes.boundaryDistance)
        #if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT
        let lineage = try SelectedHoleRenderLineage(geometryDigest: geometry.digest,
            encodedActions: geometry.lineage.encodedActions())
        payload = try payload.attachingGeometricLineage(lineage)
        #endif
        try authorize(snapshot, source: source)
        return payload
    }
}

#endif

#else
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT
// Diagnostic compatibility name only: the owner/probe/cache implementation is unchanged.
// This build selects frozen V5 geometry only; NOT_VISUALLY_ACCEPTED; owner methods are unchanged.
typealias SelectedHoleMappedMeshV2 = SelectedHoleMappedMeshV5
import Foundation
// Same counted-string digest utility previously supplied by the V4 leaf.
extension SelectedHoleMappedMeshV5 {
 static func digest(_ parts:[String])->String {var e=Encoding();e.string("hole-v2-counted-be-bits/1");e.u(UInt64(parts.count));for s in parts {e.string(s)};return e.hash}
}
#if HOLE_V2_LEAF
@testable import BalloonCore
#endif
/// The eventual owner accessor must copy existing caches only; no refresh/target solve.
protocol HoleV2ReadbackSource:AnyObject {func copyHoleV2Readback()throws->HoleV2Readback}
struct HoleV2Readback:Equatable {
 let incarnation:UUID,revision:UInt64,root:ObjectIdentifier
 let material:String
 let committedMeshDigest:String?
 let positions:[Vector2],boundaryLambda:[Float],displayShapes:[Float]
 let lambdaMax:Float
}
struct SelectedHoleMappedMeshAdmissionV2 {
 enum Failure:Error {case identity,stale,incomplete}
 struct GeometryReceipt {
  fileprivate let owner:ObjectIdentifier,incarnation:UUID,from:UInt64,to:UInt64,material:String
  let geometry:SelectedHoleMappedMeshV2.Geometry
 }
 struct CommittedGeometryReceipt {fileprivate let geometryReceipt:GeometryReceipt;fileprivate let root:ObjectIdentifier}
 struct Snapshot {
  fileprivate let owner:ObjectIdentifier,incarnation:UUID,revision:UInt64,root:ObjectIdentifier,material:String
  let geometry:SelectedHoleMappedMeshV2.Geometry
  let attributes:SelectedHoleMappedMeshV2.Attributes
  let readbackDigest:String
 }
 let realizer:SelectedHoleMappedMeshV2
 let material:String
 init(prepared:PreparedApprovedHoleGeometry,material:String)throws {guard !material.isEmpty else {throw Failure.identity};realizer=try .init(prepared);self.material=material}
 func verify(_ pose:[Vector2],owner:AnyObject,incarnation:UUID,from:UInt64,to:UInt64)throws->GeometryReceipt {
  guard to==from || (from<UInt64.max && to==from+1) else {throw Failure.identity}
  return .init(owner:ObjectIdentifier(owner),incarnation:incarnation,from:from,to:to,material:material,geometry:try realizer.realize(pose))
 }
 func authorize(_ r:GeometryReceipt,pose:[Vector2],owner:AnyObject,incarnation:UUID,revision:UInt64,committed:Bool)throws {
  guard r.owner==ObjectIdentifier(owner),r.incarnation==incarnation,(committed ? r.to:r.from)==revision,r.material==material,r.geometry.reference==realizer.prepared.referenceIdentity,r.geometry.policy==realizer.policy.identity,Self.bits(pose)==Self.bits(r.geometry.boundary) else {throw Failure.stale}
 }
 private static func bits(_ p:[Vector2])->[UInt64] {p.flatMap{[$0.x.bitPattern,$0.y.bitPattern]}}
 private static func readbackBits(_ r:HoleV2Readback)->String {
  var e=SelectedHoleMappedMeshV2.Encoding();e.string("hole-v2-readback-counted-be-bits/1");e.string(r.incarnation.uuidString);e.u(r.revision);e.u(UInt64(UInt(bitPattern:r.root)));e.string(r.material);e.string(r.committedMeshDigest ?? "missing");e.points(r.positions);e.floats(r.boundaryLambda);e.floats(r.displayShapes);e.u(UInt64(r.lambdaMax.bitPattern));return e.hash
 }
 /// Requires the source to expose the digest actually paired with its committed coverage root.
 /// SoftBalloon conformance/commit binding is intentionally not implemented in this pure leaf.
 func committed(_ r:GeometryReceipt,source:HoleV2ReadbackSource)throws->CommittedGeometryReceipt {
  let state=try source.copyHoleV2Readback()
  try authorize(r,pose:state.positions,owner:source,incarnation:state.incarnation,revision:state.revision,committed:true)
  guard state.material==material,state.committedMeshDigest==r.geometry.digest else {throw Failure.stale}
  return .init(geometryReceipt:r,root:state.root)
 }
 func finalize(_ committed:CommittedGeometryReceipt,source:HoleV2ReadbackSource)throws->Snapshot {
  let r=committed.geometryReceipt
  let before=try source.copyHoleV2Readback()
  guard before.root==committed.root,before.committedMeshDigest==r.geometry.digest else {throw Failure.stale}
  try authorize(r,pose:before.positions,owner:source,incarnation:before.incarnation,revision:before.revision,committed:true)
  guard before.material==material else {throw Failure.identity}
  let a=try realizer.attributes(r.geometry,boundaryLambda:before.boundaryLambda,displayShapes:before.displayShapes,lambdaMax:before.lambdaMax)
  let after=try source.copyHoleV2Readback()
  guard Self.readbackBits(before)==Self.readbackBits(after) else {throw Failure.stale}
  return .init(owner:ObjectIdentifier(source),incarnation:before.incarnation,revision:before.revision,root:before.root,material:material,geometry:r.geometry,attributes:a,readbackDigest:SelectedHoleMappedMeshV2.digest([Self.readbackBits(before),r.geometry.digest,a.digest]))
 }
 func authorize(_ s:Snapshot,source:HoleV2ReadbackSource)throws {
  let r=try source.copyHoleV2Readback()
  guard s.owner==ObjectIdentifier(source),s.incarnation==r.incarnation,s.revision==r.revision,s.root==r.root,s.material==material,r.material==material,s.geometry.reference==realizer.prepared.referenceIdentity,s.geometry.policy==realizer.policy.identity,
   s.readbackDigest==SelectedHoleMappedMeshV2.digest([Self.readbackBits(r),s.geometry.digest,s.attributes.digest]) else {throw Failure.stale}
 }
}
#endif

#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT && BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
// Append to SelectedHoleMappedMeshAdmissionV2.swift in the reviewed mapped-owner composition.
// Same-file placement is required for fileprivate committed identity fields.
extension SelectedHoleMappedMeshAdmissionV2 {
    func renderPayload(_ snapshot: Snapshot, source: HoleV2ReadbackSource,
                       balloonID: BalloonID, shape: String, sourceIdentity: String,
                       loopSizes: [Int]) throws -> SelectedHoleRenderPayload {
        try authorize(snapshot, source: source)
        guard shape == realizer.prepared.content.family.rawValue,
              sourceIdentity == SelectedHoleRenderBuildIdentity.sourceIdentity else {
            throw SelectedHoleRenderPayload.Failure.identity
        }
        let geometry = snapshot.geometry, attributes = snapshot.attributes
        let binding = SelectedHoleRenderPayload.Binding(balloonID: balloonID, shape: shape,
            incarnation: snapshot.incarnation, revision: snapshot.revision,
            committedRoot: String(UInt(bitPattern: snapshot.root)), sourceIdentity: sourceIdentity,
            atlasIdentity: realizer.prepared.preparationReceipt.resourceSHA256,
            referenceIdentity: geometry.reference, policyIdentity: geometry.policy,
            materialIdentity: snapshot.material, geometryDigest: geometry.digest,
            attributeDigest: attributes.digest, readbackDigest: snapshot.readbackDigest)
        var indices = [UInt32]()
        for triangle in geometry.triangles {
            guard triangle.count == 3 else { throw SelectedHoleRenderPayload.Failure.index }
            for index in triangle {
                guard let value = UInt32(exactly: index) else { throw SelectedHoleRenderPayload.Failure.index }
                indices.append(value)
            }
        }
        let payload = try SelectedHoleRenderPayload(binding: binding,
            physicalBoundary: geometry.boundary.map { SIMD2(Float($0.x), Float($0.y)) },
            loopSizes: loopSizes,
            worldFloat: geometry.worldFloat.map { SIMD2(Float($0.x), Float($0.y)) },
            uvFloat: geometry.uvFloat.map { SIMD2(Float($0.x), Float($0.y)) }, indices: indices,
            lambda: attributes.lambda, regionShape: attributes.regionShape,
            boundaryDistance: attributes.boundaryDistance)
        try authorize(snapshot, source: source)
        return payload
    }
}

#endif

#endif

#if BALLOON_SELECTED_HOLE_CHART_TRANSPORT_V1 && BALLOON_SELECTED_HOLE_MAPPED_MESH_V3_DIAGNOSTIC
extension SelectedHoleMappedMeshAdmissionV2 {
 func chartIdentityPublication(_ snapshot:Snapshot,source:HoleV2ReadbackSource,balloonID:BalloonID,shape:String,sourceIdentity:String,physicalReference:String,loopSizes:[Int])throws->(SelectedHoleChartRenderPayloadV1,SelectedHoleChartRenderPayloadV1.ExpectedPublication) {
  try authorize(snapshot,source:source)
  guard shape=="donut",shape==realizer.prepared.content.family.rawValue,sourceIdentity==SelectedHoleRenderBuildIdentity.sourceIdentity else {throw SelectedHoleChartRenderPayloadV1.Failure.identity}
  #if BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2
  let g=try snapshot.geometry.requireLegacy(),a=snapshot.attributes,originalCount=realizer.prepared.content.mapping.uv.count
  #else
  let g=snapshot.geometry,a=snapshot.attributes,originalCount=realizer.prepared.content.mapping.uv.count
  #endif
  guard g.worldFloat.count<=4096,g.triangles.count<=8192,g.samples.count<=384,g.lineage.actions.count<=512 else {throw SelectedHoleChartRenderPayloadV1.Failure.counts}
  // Trusted owner data produces expected binding before any payload is accepted.
  let binding=SelectedHoleRenderPayload.Binding(balloonID:balloonID,shape:shape,incarnation:snapshot.incarnation,revision:snapshot.revision,committedRoot:String(UInt(bitPattern:snapshot.root)),sourceIdentity:sourceIdentity,atlasIdentity:realizer.prepared.preparationReceipt.resourceSHA256,referenceIdentity:g.reference,policyIdentity:g.policy,materialIdentity:snapshot.material,geometryDigest:g.digest,attributeDigest:a.digest,readbackDigest:snapshot.readbackDigest)
  let physical=g.boundary.map{SIMD2(Float($0.x),Float($0.y))},world=g.worldFloat.map{SIMD2(Float($0.x),Float($0.y))},uv=g.uvFloat.map{SIMD2(Float($0.x),Float($0.y))}
  var indices=[UInt32]()
  for t in g.triangles {guard t.count==3 else {throw SelectedHoleChartRenderPayloadV1.Failure.index};for i in t {guard let u=UInt32(exactly:i) else {throw SelectedHoleChartRenderPayloadV1.Failure.index};indices.append(u)}}
  var rows=SelectedHoleMappedMeshV5.Encoding();rows.string("native-original-logical-material-and-generated-samples/1");rows.u(UInt64(originalCount));rows.u(UInt64(g.samples.count))
  for (offset,row) in g.samples.enumerated(){guard row.vertices.count==3,row.weights.count==3,row.vertices.allSatisfy({$0>=0 && $0<originalCount}) else {throw SelectedHoleChartRenderPayloadV1.Failure.index};rows.u(UInt64(originalCount+offset));rows.u(UInt64(row.face));rows.ints(row.vertices);rows.doubles(row.weights);rows.points([row.uv])}
  let lineage=try g.lineage.encodedActions()
  let trustedDigest=try SelectedHoleChartRenderPayloadV1.encoded(binding:binding,physicalReference:physicalReference,originalLogicalCount:originalCount,physicalBoundary:physical,loopSizes:loopSizes,logicalUV:uv,lambda:a.lambda,shape:a.regionShape,distance:a.boundaryDistance,world:world,indices:indices,materialRows:rows.data,lineage:lineage)
  let expected=SelectedHoleChartRenderPayloadV1.ExpectedPublication(ownerBinding:binding,physicalReference:physicalReference,transportDigest:trustedDigest)
  let payload=try SelectedHoleChartRenderPayloadV1(ownerBinding:binding,physicalReference:physicalReference,originalLogicalCount:originalCount,physicalBoundary:physical,loopSizes:loopSizes,logicalUV:uv,lambda:a.lambda,shape:a.regionShape,distance:a.boundaryDistance,world:world,indices:indices,materialRows:rows.data,lineage:lineage)
  try payload.validateDiagnostic(expected:expected,balloonID:balloonID,shape:shape,physicalReference:physicalReference,physicalBoundary:physical,loopSizes:loopSizes,allowDiagnosticRaw:true)
  try authorize(snapshot,source:source)
  return (payload,expected)
 }
}
#endif

#if BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2
extension SelectedHoleMappedMeshAdmissionV2 {
 func chartPublication(_ snapshot:Snapshot,source:HoleV2ReadbackSource,balloonID:BalloonID,shape:String,sourceIdentity:String,physicalReference:String,loopSizes:[Int])throws->(SelectedHoleChartRenderPayloadV2,SelectedHoleChartRenderPayloadV2.Expected) {
  try authorize(snapshot,source:source)
  guard case .chart(let g)=snapshot.geometry,chartRealizer != nil,shape=="donut",sourceIdentity==SelectedHoleRenderBuildIdentity.sourceIdentity else{throw SelectedHoleChartConsumerFailure.identity}
  let a=snapshot.attributes
  let binding=SelectedHoleRenderPayload.Binding(balloonID:balloonID,shape:shape,incarnation:snapshot.incarnation,revision:snapshot.revision,committedRoot:String(UInt(bitPattern:snapshot.root)),sourceIdentity:sourceIdentity,atlasIdentity:realizer.prepared.preparationReceipt.resourceSHA256,referenceIdentity:g.reference,policyIdentity:g.policy,materialIdentity:snapshot.material,geometryDigest:g.digest,attributeDigest:a.digest,readbackDigest:snapshot.readbackDigest)
  guard let capability=chartConsumer else{throw SelectedHoleChartConsumerFailure.incompatibleConsumer}
  let trusted=try SelectedHoleChartRenderPayloadV2.digest(binding:binding,physicalReference:physicalReference,g:g,lambda:a.lambda,shape:a.regionShape,distance:a.boundaryDistance,loops:loopSizes,admittedConsumer:capability)
  let expected=SelectedHoleChartRenderPayloadV2.Expected(ownerBinding:binding,physicalReference:physicalReference,transportDigest:trusted)
  let payload=try SelectedHoleChartRenderPayloadV2(binding:binding,physicalReference:physicalReference,g:g,a:a,loops:loopSizes,admittedConsumer:capability)
  var validationConsumer=SelectedHoleChartRenderPayloadV2.Consumer.rawDiagnosticCPU
  #if BALLOON_SELECTED_HOLE_CHART_METAL_APP_DIAGNOSTIC_V1
  if capability == .diagnosticMetalPermittedV2 {validationConsumer = .rawDiagnosticMetalPermittedV2}
  #endif
  try payload.validate(expected:expected,physical:g.boundary.map{SIMD2(Float($0.x),Float($0.y))},loops:loopSizes,consumer:validationConsumer)
  try authorize(snapshot,source:source);return(payload,expected)
 }
}
#endif
