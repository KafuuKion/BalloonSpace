#if BALLOON_SELECTED_HOLE_CHART_TRANSPORT_V1
import Foundation
import CryptoKit
/// Default-off genuine-owner transport. Stage B supports identity source meshes only.
/// Raw diagnostic policy is deliberately ineligible for ordinary production drawing.
public struct SelectedHoleChartRenderPayloadV1:Equatable,Sendable {
 public static let schema="selected-hole-logical-draw-owner-transport/1"
 public static let rawPolicy="diagnostic-raw-source-fields/1-no-smoothing-no-normal-no-artistic-shading"
 public enum Failure:Error {case disabled,identity,counts,index,physical,policy,transport,nonfinite}
 public struct ExpectedPublication:Equatable,Sendable {
  public let ownerBinding:SelectedHoleRenderPayload.Binding
  public let physicalReference:String
  public let transportDigest:String
  // Internal construction is restricted to the trusted Core publication composition.
  init(ownerBinding:SelectedHoleRenderPayload.Binding,physicalReference:String,transportDigest:String){self.ownerBinding=ownerBinding;self.physicalReference=physicalReference;self.transportDigest=transportDigest}
 }
 public let ownerBinding:SelectedHoleRenderPayload.Binding
 public let physicalReference:String
 public let originalLogicalCount:Int
 public let physicalBoundary:[SIMD2<Float>],loopSizes:[Int]
 public let logicalUV:[SIMD2<Float>],logicalLambda:[Float],logicalShape:[Float],logicalDistance:[Float]
 public let drawWorld:[SIMD2<Float>],indices:[UInt32],logicalToDraw:[Int],drawToLogical:[Int]
 public let materialRows:Data,geometricLineage:Data
 public let visualPolicy:String,frame:String,transportDigest:String
 static func encoded(binding:SelectedHoleRenderPayload.Binding,physicalReference:String,originalLogicalCount:Int,physicalBoundary:[SIMD2<Float>],loopSizes:[Int],logicalUV:[SIMD2<Float>],lambda:[Float],shape:[Float],distance:[Float],world:[SIMD2<Float>],indices:[UInt32],materialRows:Data,lineage:Data)throws->String {
  let n=world.count
  guard n>0,n<=4096,originalLogicalCount>0,originalLogicalCount<=n,physicalBoundary.count<=originalLogicalCount,
   logicalUV.count==n,lambda.count==n,shape.count==n,distance.count==n,loopSizes.count==2,loopSizes.allSatisfy({$0>=3 && $0<=4096}),loopSizes.reduce(0,+)==physicalBoundary.count,
   !indices.isEmpty,indices.count%3==0,indices.count<=3*8192,materialRows.count<=256*1024,lineage.count<=2*1024*1024 else {throw Failure.counts}
  guard indices.allSatisfy({Int($0)<n}) else {throw Failure.index}
  guard (physicalBoundary+logicalUV+world).allSatisfy({$0.x.isFinite && $0.y.isFinite}),(lambda+shape+distance).allSatisfy({$0.isFinite}) else {throw Failure.nonfinite}
  guard !physicalReference.isEmpty,physicalReference.utf8.count<=4096 else {throw Failure.identity}
  guard physicalBoundary.indices.allSatisfy({physicalBoundary[$0].x.bitPattern==world[$0].x.bitPattern && physicalBoundary[$0].y.bitPattern==world[$0].y.bitPattern}) else {throw Failure.physical}
  var e=SelectedHoleMappedMeshV5.Encoding();e.string(schema);e.string(rawPolicy);e.string("identity-source-mesh/1-world-Float-origin-zero");e.string(String(binding.balloonID));e.string(binding.shape);e.string(binding.incarnation.uuidString);e.u(binding.revision)
  for s in [binding.committedRoot,binding.sourceIdentity,binding.atlasIdentity,binding.referenceIdentity,binding.policyIdentity,binding.materialIdentity,binding.geometryDigest,binding.attributeDigest,binding.readbackDigest,physicalReference]{guard !s.isEmpty,s.utf8.count<=4096 else {throw Failure.identity};e.string(s)}
  e.u(UInt64(originalLogicalCount));e.ints(loopSizes)
  for array in [physicalBoundary,logicalUV,world]{e.u(UInt64(array.count));for p in array{e.u(UInt64(p.x.bitPattern));e.u(UInt64(p.y.bitPattern))}}
  for a in [lambda,shape,distance]{e.floats(a)}
  e.u(UInt64(indices.count));for i in indices{e.u(UInt64(i))};e.ints(Array(0..<n));e.ints(Array(0..<n))
  for d in [materialRows,lineage]{e.u(UInt64(d.count));e.data.append(d)}
  return e.hash
 }
 init(ownerBinding:SelectedHoleRenderPayload.Binding,physicalReference:String,originalLogicalCount:Int,physicalBoundary:[SIMD2<Float>],loopSizes:[Int],logicalUV:[SIMD2<Float>],lambda:[Float],shape:[Float],distance:[Float],world:[SIMD2<Float>],indices:[UInt32],materialRows:Data,lineage:Data)throws {
  let hash=try Self.encoded(binding:ownerBinding,physicalReference:physicalReference,originalLogicalCount:originalLogicalCount,physicalBoundary:physicalBoundary,loopSizes:loopSizes,logicalUV:logicalUV,lambda:lambda,shape:shape,distance:distance,world:world,indices:indices,materialRows:materialRows,lineage:lineage)
  self.ownerBinding=ownerBinding;self.physicalReference=physicalReference;self.originalLogicalCount=originalLogicalCount;self.physicalBoundary=physicalBoundary;self.loopSizes=loopSizes;self.logicalUV=logicalUV;self.logicalLambda=lambda;self.logicalShape=shape;self.logicalDistance=distance;self.drawWorld=world;self.indices=indices;self.logicalToDraw=Array(0..<world.count);self.drawToLogical=Array(0..<world.count);self.materialRows=materialRows;self.geometricLineage=lineage;self.visualPolicy=Self.rawPolicy;self.frame="identity-source-mesh/1-world-Float-origin-zero";self.transportDigest=hash
 }
 public func validateDiagnostic(expected:ExpectedPublication,balloonID:BalloonID,shape:String,physicalReference:String,physicalBoundary:[SIMD2<Float>],loopSizes:[Int],allowDiagnosticRaw:Bool)throws {
  guard allowDiagnosticRaw,visualPolicy==Self.rawPolicy,frame=="identity-source-mesh/1-world-Float-origin-zero" else {throw Failure.policy}
  guard ownerBinding==expected.ownerBinding,ownerBinding.balloonID==balloonID,ownerBinding.shape==shape,self.physicalReference==physicalReference,expected.physicalReference==physicalReference,self.loopSizes==loopSizes else {throw Failure.identity}
  guard self.physicalBoundary.count==physicalBoundary.count,self.physicalBoundary.indices.allSatisfy({self.physicalBoundary[$0].x.bitPattern==physicalBoundary[$0].x.bitPattern && self.physicalBoundary[$0].y.bitPattern==physicalBoundary[$0].y.bitPattern}) else {throw Failure.physical}
  guard logicalToDraw==Array(0..<drawWorld.count),drawToLogical==Array(0..<drawWorld.count) else {throw Failure.index}
  let digest=try Self.encoded(binding:ownerBinding,physicalReference:physicalReference,originalLogicalCount:originalLogicalCount,physicalBoundary:physicalBoundary,loopSizes:loopSizes,logicalUV:logicalUV,lambda:logicalLambda,shape:logicalShape,distance:logicalDistance,world:drawWorld,indices:indices,materialRows:materialRows,lineage:geometricLineage)
  guard digest==transportDigest,digest==expected.transportDigest else {throw Failure.transport}
 }
 public func requireOrdinaryProductionDraw()throws {throw Failure.policy}
}
#endif
