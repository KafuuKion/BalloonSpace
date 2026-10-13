#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT
#if HOLE_CONTACT_LEAF
@testable import BalloonCore
#endif
import Foundation
/// Proposed topology policy only; does not authorize contact root creation or runtime.
struct SelectedHoleContactDomain {
 static let version="selected-hole-real-body-edges/physical-cycle-distance/1"
 enum Failure:Error {case topology,invalidRing}
 static var hardPairEnvelope:Int {
  let maximumEdges=PreparedApprovedHoleGeometry.Family.allCases.map{$0.descriptor.boundaryCount-5}.max()!
  return maximumEdges*(maximumEdges-1)/2
 }
 let geometryIdentity:String
 let sourceSHA256:String
 let next:[Int]
 let bodyEdgeStarts:[Int]
 private let bodyEdges:Set<Int>
 private let loop:[Int]
 private let offset:[Int]
 private let lengths:[Int]
 init(prepared:PreparedApprovedHoleGeometry,next:[Int]) throws {
  let c=prepared.content,n=c.frames.standard.count
  guard next.count==n,c.nozzleMembrane.count==5,c.bodyMembrane.count==n-5 else {throw Failure.topology}
  var loop=Array(repeating:-1,count:n),offset=loop,lengths=[Int]()
  for (ci,physicalLoop) in c.loops.enumerated() {
   let ids=Array(physicalLoop.start..<(physicalLoop.start+physicalLoop.count))
   lengths.append(ids.count)
   for (k,i) in ids.enumerated() {
    guard (0..<n).contains(i),loop[i] == -1,next[i]==ids[(k+1)%ids.count] else {throw Failure.topology}
    loop[i]=ci;offset[i]=k
   }
  }
  guard !loop.contains(-1),c.bodyMembrane.allSatisfy({next[$0.a]==$0.b}) else {throw Failure.topology}
  self.next=next;self.loop=loop;self.offset=offset;self.lengths=lengths
  bodyEdgeStarts=c.bodyMembrane.map{$0.a}.sorted();bodyEdges=Set(bodyEdgeStarts)
  guard bodyEdges.count==bodyEdgeStarts.count else {throw Failure.topology}
  geometryIdentity=prepared.referenceIdentity;sourceSHA256=prepared.preparationReceipt.resourceSHA256
 }
 func eligible(_ i:Int,_ j:Int,minimumRing:Int) throws -> Bool {
  guard minimumRing>=0 else {throw Failure.invalidRing}
  guard bodyEdges.contains(i),bodyEdges.contains(j),i != j else {return false}
  guard i != next[j],next[i] != j,next[i] != next[j] else {return false}
  if loop[i] != loop[j] {return true}
  let distance=abs(offset[i]-offset[j]);return min(distance,lengths[loop[i]]-distance)>minimumRing
 }
 func pairs(minimumRing:Int) throws -> [CoveragePair] {
  var result=[CoveragePair]()
  for (a,i) in bodyEdgeStarts.enumerated() {for j in bodyEdgeStarts.dropFirst(a+1) {
   if try eligible(i,j,minimumRing:minimumRing) {result.append(CoveragePair(i,next[i],j,next[j]))}
  }}
  return result.sorted()
 }
 func capacity(minimumRing:Int) throws -> SelectedHoleContactCapacity {
  let pairs=try self.pairs(minimumRing:minimumRing)
  guard finitePairEnvelope<=Self.hardPairEnvelope else {throw Failure.topology}
  return SelectedHoleContactCapacity(domain:self,minimumRing:minimumRing,pairs:pairs)
 }
 var policyBinding:String { Self.version+"|"+sourceSHA256+"|"+geometryIdentity+"|\(next)|\(loop)|\(offset)|\(lengths)|\(bodyEdgeStarts)|\(finitePairEnvelope)" }
 var finitePairEnvelope:Int {bodyEdgeStarts.count*(bodyEdgeStarts.count-1)/2}
}

/// Capability created only by authenticated topology derivation. No decoding path.
struct SelectedHoleContactCapacity {
 let limit:Int
 let vertexCount:Int
 let pairs:[CoveragePair]
 let minimumRing:Int
 let policyBinding:String
 fileprivate init(domain:SelectedHoleContactDomain,minimumRing:Int,pairs:[CoveragePair]) {
  limit=domain.finitePairEnvelope;vertexCount=domain.next.count;self.pairs=pairs
  self.minimumRing=minimumRing;policyBinding=domain.policyBinding+"|minRing=\(minimumRing)"
 }
}
#endif
