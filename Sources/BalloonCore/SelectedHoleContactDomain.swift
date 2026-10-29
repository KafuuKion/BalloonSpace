#if (BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
#if HOLE_CONTACT_LEAF
@testable import BalloonCore
#endif
import Foundation
/// Strict selected-hole physical topology. This derives finite pair membership;
/// only the existing authenticated owner can certify/commit its motion.
struct SelectedHoleContactDomain {
 static let version="selected-hole-all-real-membrane-edges/shared-endpoint-exclusion/2"
 enum Failure:Error {case topology,invalidRing}
 static var hardPairEnvelope:Int {
  let maximumEdges=PreparedApprovedHoleGeometry.Family.allCases.map{$0.descriptor.boundaryCount}.max()!
  return maximumEdges*(maximumEdges-1)/2
 }
 let geometryIdentity:String
 let sourceSHA256:String
 let next:[Int]
 let bodyEdgeStarts:[Int]
 let physicalEdgeStarts:[Int]
 private let physicalEdges:Set<Int>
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
  bodyEdgeStarts=c.bodyMembrane.map{$0.a}.sorted()
  let membrane=c.bodyMembrane+c.nozzleMembrane
  physicalEdgeStarts=membrane.map{$0.a}.sorted();physicalEdges=Set(physicalEdgeStarts)
  guard Set(bodyEdgeStarts).count==bodyEdgeStarts.count,
        physicalEdgeStarts==Array(0..<n),physicalEdges.count==n,
        membrane.allSatisfy({next[$0.a]==$0.b}),
        Set(c.bodyMembrane.map{$0.a}).isDisjoint(with:Set(c.nozzleMembrane.map{$0.a})) else {throw Failure.topology}
  geometryIdentity=prepared.referenceIdentity;sourceSHA256=prepared.preparationReceipt.resourceSHA256
 }
 func eligible(_ i:Int,_ j:Int,minimumRing:Int) throws -> Bool {
  guard minimumRing>=0 else {throw Failure.invalidRing}
  guard physicalEdges.contains(i),physicalEdges.contains(j),i != j else {return false}
  guard i != next[j],next[i] != j,next[i] != next[j] else {return false}
  // Ring/nozzle exemptions belong to the ordinary contact approximation.
  // Selected-hole publication requires every real nonadjacent physical pair.
  // minimumRing remains serialized for conservative global policy invalidation.
  return true
 }
 func pairs(minimumRing:Int) throws -> [CoveragePair] {
  var result=[CoveragePair]()
  for (a,i) in physicalEdgeStarts.enumerated() {for j in physicalEdgeStarts.dropFirst(a+1) {
   if try eligible(i,j,minimumRing:minimumRing) {result.append(CoveragePair(i,next[i],j,next[j]))}
  }}
  return result.sorted()
 }
 func capacity(minimumRing:Int) throws -> SelectedHoleContactCapacity {
  let pairs=try self.pairs(minimumRing:minimumRing)
  guard finitePairEnvelope<=Self.hardPairEnvelope else {throw Failure.topology}
  return SelectedHoleContactCapacity(domain:self,minimumRing:minimumRing,pairs:pairs)
 }
 var policyBinding:String { Self.version+"|"+sourceSHA256+"|"+geometryIdentity+"|\(next)|\(loop)|\(offset)|\(lengths)|\(bodyEdgeStarts)|\(physicalEdgeStarts)|\(finitePairEnvelope)" }
 var finitePairEnvelope:Int {physicalEdgeStarts.count*(physicalEdgeStarts.count-1)/2}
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
