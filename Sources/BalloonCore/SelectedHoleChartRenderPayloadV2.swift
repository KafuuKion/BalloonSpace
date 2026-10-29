#if BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2
import Foundation
import CryptoKit
/// All reachable members are immutable value arrays/records. No owner object or executable closure crosses this boundary.
struct SelectedHoleChartRenderPayloadV2:@unchecked Sendable,Equatable {
 static let schema="selected-hole-logical-draw-owner-transport/6-multipatch-count-capacity-chart-CPU"
 static let policy="diagnostic-raw-source-fields/2-independent-chart-no-smoothing-normal-artistic-shading"
 static let frame="body-local-Float/1-physical-bbox-midpoint-Double-origin"
 struct Expected:Equatable,Sendable {
  let ownerBinding:SelectedHoleRenderPayload.Binding,physicalReference:String,transportDigest:String
 }
 let ownerBinding:SelectedHoleRenderPayload.Binding,physicalReference:String,transportDigest:String
 let geometry:SelectedHoleIndependentChartRealizer.Geometry
 let logicalLambda:[Float],logicalShape:[Float],logicalDistance:[Float],loopSizes:[Int]
 #if BALLOON_SELECTED_HOLE_CHART_METAL_APP_DIAGNOSTIC_V1
 static let metalConsumptionContract="app-offscreen-independent-chart/permitted-metal-v2/1"
 let admittedConsumer:SelectedHoleChartConsumerCapability
 #endif
 let rawPolicy:String,coordinateFrame:String
 static func ==(a:Self,b:Self)->Bool {
   #if BALLOON_SELECTED_HOLE_CHART_METAL_APP_DIAGNOSTIC_V1
   guard a.admittedConsumer==b.admittedConsumer else{return false}
   #endif
   return a.ownerBinding==b.ownerBinding && a.physicalReference==b.physicalReference && a.transportDigest==b.transportDigest && a.geometry.provenance==b.geometry.provenance && a.logicalLambda==b.logicalLambda && a.logicalShape==b.logicalShape && a.logicalDistance==b.logicalDistance && a.loopSizes==b.loopSizes && a.rawPolicy==b.rawPolicy && a.coordinateFrame==b.coordinateFrame
 }
 static func authenticateProvenance(_ data:Data,expected:String)throws {
  guard data.count<=8*1024*1024,SHA256.hash(data:data).map({String(format:"%02x",$0)}).joined()==expected else{throw SelectedHoleChartConsumerFailure.identity}
 }
 static func requireDigest(_ actual:String,_ expected:String)throws {guard actual==expected else{throw SelectedHoleChartConsumerFailure.identity}}
 // Separate bounded publication check. Reservation2088 covers32 fixed field/
 // iterator steps and512 iterations at4 units; it is not realization work.
 @discardableResult static func authenticateComputationalPolicy(_ g:SelectedHoleIndependentChartRealizer.Geometry,declared:String)throws->Int {
  let reservation=2088
  guard g.hashExecuted,g.hashEscrow==(g.provenance.count+7)/8,g.work>=g.capacity.bookkeepingWork,g.work<=g.capacity.limit else {throw SelectedHoleChartConsumerFailure.identity}
  var a=g.policy.utf8.makeIterator(),b=declared.utf8.makeIterator()
  for _ in 0..<512 {
   let x=a.next(),y=b.next()
   guard x==y else {throw SelectedHoleChartConsumerFailure.identity}
   if x==nil {return reservation}
  }
  throw SelectedHoleChartConsumerFailure.identity
 }
 static func authenticateMaterialSource(_ g:SelectedHoleIndependentChartRealizer.Geometry,binding:SelectedHoleRenderPayload.Binding)throws {
  _ = try authenticateComputationalPolicy(g,declared:binding.policyIdentity)
  _ = try SelectedHoleIndependentChartRealizer.authenticateSourceDeclaration(g,source:g.source,resource:binding.atlasIdentity,reference:binding.referenceIdentity,schema:1,conversion:1)
 }
 static func digest(binding:SelectedHoleRenderPayload.Binding,physicalReference:String,g:SelectedHoleIndependentChartRealizer.Geometry,lambda:[Float],shape:[Float],distance:[Float],loops:[Int],admittedConsumer:SelectedHoleChartConsumerCapability = .diagnosticRawCPU)throws->String {
  try authenticateMaterialSource(g,binding:binding)
  let n=g.logicalWorld.count
  guard n>0,n<=4096,lambda.count==n,shape.count==n,distance.count==n,g.logicalUV.count==n,g.logicalLocalFloat.count==n,g.drawToLogical.count<=n,g.logicalToDraw.count==n,g.triangles.count<=8192,g.boundary.count<=n,loops.count==2,loops.allSatisfy({$0>=3 && $0<=4096}),loops.reduce(0,+)==g.boundary.count,g.provenance.count<=8*1024*1024 else {throw SelectedHoleChartConsumerFailure.counts}
  guard lambda.allSatisfy({$0.isFinite}),shape.allSatisfy({$0.isFinite}),distance.allSatisfy({$0.isFinite}),binding.geometryDigest==g.digest else {throw SelectedHoleChartConsumerFailure.identity}
  try authenticateProvenance(g.provenance,expected:g.digest)
  var e=SelectedHoleMappedMeshV5.Encoding();e.string(schema);e.string(policy);e.string(frame)
  e.string(String(binding.balloonID));e.string(binding.shape);e.string(binding.incarnation.uuidString);e.u(binding.revision)
  for s in [binding.committedRoot,binding.sourceIdentity,binding.atlasIdentity,binding.referenceIdentity,binding.policyIdentity,binding.materialIdentity,binding.geometryDigest,binding.attributeDigest,binding.readbackDigest,physicalReference] {guard !s.isEmpty,s.utf8.count<=4096 else {throw SelectedHoleChartConsumerFailure.identity};e.string(s)}
  e.ints(loops);e.floats(lambda);e.floats(shape);e.floats(distance)
  #if BALLOON_SELECTED_HOLE_CHART_METAL_APP_DIAGNOSTIC_V1
  if admittedConsumer == .diagnosticMetalPermittedV2 {e.string("diagnostic-consumption-extension/1");e.string(metalConsumptionContract)}
  #else
  guard admittedConsumer == .diagnosticRawCPU else {throw SelectedHoleChartConsumerFailure.incompatibleConsumer}
  #endif
  return e.hash
 }
 init(binding:SelectedHoleRenderPayload.Binding,physicalReference:String,g:SelectedHoleIndependentChartRealizer.Geometry,a:SelectedHoleAdmittedAttributes,loops:[Int],admittedConsumer:SelectedHoleChartConsumerCapability = .diagnosticRawCPU)throws {
  #if BALLOON_SELECTED_HOLE_CHART_METAL_APP_DIAGNOSTIC_V1
  self.admittedConsumer=admittedConsumer
  #endif
  ownerBinding=binding;self.physicalReference=physicalReference;geometry=g;logicalLambda=a.lambda;logicalShape=a.regionShape;logicalDistance=a.boundaryDistance;loopSizes=loops;rawPolicy=Self.policy;coordinateFrame=Self.frame
  transportDigest=try Self.digest(binding:binding,physicalReference:physicalReference,g:g,lambda:a.lambda,shape:a.regionShape,distance:a.boundaryDistance,loops:loops,admittedConsumer:admittedConsumer)
 }
 enum Consumer {case rawDiagnosticCPU,legacyRenderer,smoothing,normals,artisticShading,legacyExport
  #if BALLOON_SELECTED_HOLE_CHART_METAL_APP_DIAGNOSTIC_V1
  case rawDiagnosticMetalPermittedV2
  #endif
 }
 func validate(expected:Expected,physical:[SIMD2<Float>],loops:[Int],consumer:Consumer)throws {
  #if BALLOON_SELECTED_HOLE_CHART_METAL_APP_DIAGNOSTIC_V1
  let permitted = (admittedConsumer == .diagnosticRawCPU && consumer == .rawDiagnosticCPU) ||
   (admittedConsumer == .diagnosticMetalPermittedV2 && consumer == .rawDiagnosticMetalPermittedV2)
  #else
  let permitted = consumer == .rawDiagnosticCPU
  #endif
  guard permitted,rawPolicy==Self.policy,coordinateFrame==Self.frame else {throw SelectedHoleChartConsumerFailure.incompatibleConsumer}
  guard ownerBinding==expected.ownerBinding,physicalReference==expected.physicalReference,loopSizes==loops,physical.count==geometry.boundary.count else {throw SelectedHoleChartConsumerFailure.identity}
  guard physical.indices.allSatisfy({physical[$0].x.bitPattern==Float(geometry.boundary[$0].x).bitPattern && physical[$0].y.bitPattern==Float(geometry.boundary[$0].y).bitPattern}) else {throw SelectedHoleChartConsumerFailure.frame}
  #if BALLOON_SELECTED_HOLE_CHART_METAL_APP_DIAGNOSTIC_V1
  let capability=admittedConsumer
  #else
  let capability=SelectedHoleChartConsumerCapability.diagnosticRawCPU
  #endif
  let value=try Self.digest(binding:ownerBinding,physicalReference:physicalReference,g:geometry,lambda:logicalLambda,shape:logicalShape,distance:logicalDistance,loops:loops,admittedConsumer:capability)
  try Self.requireDigest(value,transportDigest);try Self.requireDigest(value,expected.transportDigest)
 }
}
#endif
