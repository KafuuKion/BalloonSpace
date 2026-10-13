#if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT
import Foundation
import CryptoKit
@testable import BalloonCore

/// Detached actual-material successor. Does not publish owner snapshots or enable production draw.
struct SelectedHoleFinalVisualAdapter {
 typealias Q = BoundedRational
 enum Failure: Error, Equatable { case input, binding, versions, weights, arithmetic, ringBudget, faceBudget, insertBudget, noSharedTriangulation, dpBudget, uvPointOutside, uvPointNonunique, duplicateUV, uvOverlap, insertGeometry, nonDisk, nonmanifold, physicalMutation, insertUnionBudget, componentBudget, growthBudget, workBudget, boundaryWinding, boundaryDegenerate, boundaryCrossing }
 struct ExactWords: Decodable {
  let sign:Int,numeratorWords:[UInt32],denominatorWords:[UInt32]
  func rational() throws -> Q {try Q(sign:sign,numeratorWords:numeratorWords,denominatorWords:denominatorWords)}
 }
 struct Action: Decodable {
  let targetVertex:Int,targetVersion:Int,kind:String,parents:[Int],parentVersions:[Int]
  let weightsExact:[[String]]?,weightsDoubleBits:[String]
  let weightsExactWords:[ExactWords]?,floatWeightsExactWords:[ExactWords]?
  let floatParents:[Int]?,floatParentVersions:[Int]?,floatWeightsExact:[[String]]?
#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
  let worldDoubleBits:[String]?,worldFloatBits:[String]?
#endif
 }
 struct Lineage: Decodable {
  let schema:String,physicalCount:Int,originalRenderCount:Int,initialVersions:[Int]
#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
  let geometryDigest:String?,finalVersions:[Int]?,finalWorldDoubleBits:[[String]]?
  let outputProjection:SelectedHoleGeneratedSlotProjection?
  let constructionWorldDoubleBits:[[String]]?,constructionWorldFloatBits:[[String]]?,constructionUVBits:[[String]]?,constructionUVFloatBits:[[String]]?
#endif
  let initialWorldDoubleBits:[[String]],initialWorldFloatBits:[[String]],finalWorldFloatBits:[[String]],UVFloatBits:[[String]],triangles:[[Int]],actions:[Action]
 }
 struct Output {
  let vertices:[BalloonMeshBuffers.Vertex],indices:[UInt32],loops:[[Int]]
  let changedVisualInterior:[Int],linearEdges:[[Int]],digest:String
  let worldCertificate:SelectedHoleFinalVisualCertificate.Receipt,uvCertificate:SelectedHoleFinalVisualCertificate.Receipt
  let repairWork:Stats
 }
 private struct Mesh {var w:[Vector2],f:[Vector2],uv:[Vector2]}
 private struct Point: Hashable {let x:Q,y:Q}
 private struct Edge: Hashable {let a:Int,b:Int;var reversed:Self{Self(a:b,b:a)};var undirected:Self{a<b ? self:reversed}}
 struct Policy {
  var maximumFaces=128,maximumRing=64,maximumDP=100000,maximumInsertions=64
  var maximumInteriorPerComponent=16,maximumComponents=16,maximumGrowth=8
  var maximumInsertionFaces=4,maximumInsertionRing=6,maximumWork=2_000_000
 }
 struct Stats: Codable {
  var dpCandidates=0,diagonalRepresentationChecks=0,insertedVertices=[Int]()
  var doubleUVFaceTests=0,floatUVFaceTests=0,insertionNeighborFaceTests=0
  var containingTriangleUnions=0,insertionChildEdgeExpansionRounds=0
  var selectedFaces=0,growthRounds=0,enclosedFaces=0,witnessPairTests=0,totalWork=0
#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK
  var certifiedRawFallback=false
#if BALLOON_SELECTED_HOLE_MIXED_PHYSICAL_SMOOTHING_RAW_FALLBACK
  var mixedPhysicalRawFallback=false
#endif
#endif
 }
#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK
 // This marker is emitted only before any interior repair, when every invalid
 // smoothed face is physical-only. It cannot mask other repair/certificate errors.
#if BALLOON_SELECTED_HOLE_MIXED_PHYSICAL_SMOOTHING_RAW_FALLBACK
 private enum PhysicalSmoothingCandidateFailure:Error {case noInteriorTargets(Stats),immutablePhysicalFaceInMixedSet(Stats)}
 static let certifiedMixedRawPolicyIdentity="selected-hole-final-visual/5-mixed-physical-smoothing-raw-r1|current-zero-replay|mixed-invalid-candidate-with-immutable-physical-face|unchanged-current-raw|world+UV-certified|NOT_VISUALLY_ACCEPTED"
#else
 private enum PhysicalSmoothingCandidateFailure:Error {case noInteriorTargets(Stats)}
#endif
 static let certifiedRawPolicyIdentity="selected-hole-final-visual/4-physical-smoothing-raw-r1|current-zero-replay|physical-only-invalid-candidate|unchanged-current-raw|world+UV-certified|NOT_VISUALLY_ACCEPTED"
#endif
 private let policy:Policy
 init(policy:Policy=Policy()) {self.policy=policy}
 private func charge(_ stats:inout Stats,_ amount:Int=1)throws {
  guard amount>=0,stats.totalWork<=policy.maximumWork-amount else {throw Failure.workBudget}
  stats.totalWork += amount
 }
 private static func float(_ p:[Vector2])->[Vector2] {p.map{Vector2(x:Double(Float($0.x)),y:Double(Float($0.y)))}}
 private static func det(_ a:Vector2,_ b:Vector2,_ c:Vector2)->Double {(b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)}
 private static func edges(_ r:[Int])->[Edge] {r.indices.map{Edge(a:r[$0],b:r[($0+1)%r.count])}}
 private static func same(_ a:[Vector2],_ b:[Vector2])->Bool {a.count==b.count && zip(a,b).allSatisfy{pair in pair.0.x.bitPattern==pair.1.x.bitPattern && pair.0.y.bitPattern==pair.1.y.bitPattern}}
 private static func decode(_ x:String)throws->Double {guard x.count==16,let bits=UInt64(x,radix:16),Double(bitPattern:bits).isFinite else {throw Failure.input};return Double(bitPattern:bits)}
 private static func points(_ rows:[[String]])throws->[Vector2] {try rows.map{guard $0.count==2 else {throw Failure.input};return Vector2(x:try decode($0[0]),y:try decode($0[1]))}}
 private static func integer(_ text:String)throws->Q {
  guard !text.isEmpty,text.count<=1234 else {throw Failure.input}
  var q=Q(0);for c in text {guard let d=c.wholeNumberValue,d>=0,d<=9 else {throw Failure.input};q=try q.multiplied(by:Q(10)).adding(Q(d))};return q
 }
 private static func rational(_ row:[String])throws->Q {guard row.count==2 else {throw Failure.weights};return try integer(row[0]).divided(by:integer(row[1]))}
 private static func exactMap(_ parents:[Int],_ weights:[Q],_ points:[Vector2])throws->Vector2 {
  var x=Q(0),y=Q(0)
  for (i,w) in zip(parents,weights) {x=try x.adding(Q(exactly:points[i].x).multiplied(by:w));y=try y.adding(Q(exactly:points[i].y).multiplied(by:w))}
  return Vector2(x:try x.toDouble(),y:try y.toDouble())
 }
#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
 private func replay(_ l:Lineage,_ delta:[SIMD2<Float>])throws->[Vector2] {
  let initialD=try Self.points(l.initialWorldDoubleBits),initialF=try Self.points(l.initialWorldFloatBits)
  guard ["ordered-geometric-actions/1","ordered-geometric-actions/2","ordered-geometric-actions/3","ordered-geometric-actions/4-generated-slot-projection-experiment"].contains(l.schema),delta.count==l.originalRenderCount,initialD.count==delta.count,initialF.count==delta.count,l.initialVersions==Array(repeating:0,count:delta.count),l.actions.count<=512 else {throw Failure.input}
  let projected=l.schema=="ordered-geometric-actions/4-generated-slot-projection-experiment",baseline=delta.allSatisfy{$0.x==0 && $0.y==0}
  var projectionWork=SelectedHoleGeneratedSlotProjection.Work()
#if !BALLOON_SELECTED_HOLE_GENERATED_SLOT_PROJECTION_EXPERIMENT
  guard !projected else {throw Failure.input}
#endif
  let projection=l.outputProjection
  if projected {
   guard let p=projection,p.originalCount==l.originalRenderCount,p.physicalCount==l.physicalCount,
    let cd=l.constructionWorldDoubleBits,let cf=l.constructionWorldFloatBits,let cu=l.constructionUVBits,let cuf=l.constructionUVFloatBits,
    cd.count==p.constructionCount,cf.count==p.constructionCount,cu.count==p.constructionCount,cuf.count==p.constructionCount,
    let finalVersions=l.finalVersions,finalVersions.count==p.constructionCount,finalVersions.allSatisfy({$0>=0}) else {throw Failure.binding}
   try p.validateStructure(actionCount:l.actions.count,work:&projectionWork)
   guard try p.outputTriangles(work:&projectionWork)==l.triangles,
    try p.project(cf,work:&projectionWork)==l.finalWorldFloatBits,try p.project(cuf,work:&projectionWork)==l.UVFloatBits,
    try p.project(cd,work:&projectionWork)==l.finalWorldDoubleBits,
    Self.same(Self.float(try Self.points(cu)),try Self.points(cuf)) else {throw Failure.binding}
  } else {guard projection==nil else {throw Failure.binding}}
  var d=[Vector2](),f=[Vector2](),versions=l.initialVersions
  for i in delta.indices {
   d.append(initialD[i]+Vector2(x:Double(delta[i].x),y:Double(delta[i].y)))
   let p=SIMD2(Float(initialF[i].x),Float(initialF[i].y))+delta[i]
   f.append(Vector2(x:Double(p.x),y:Double(p.y)))
  }
  for (actionIndex,a) in l.actions.enumerated() {
   guard a.parents.count==3,a.parentVersions.count==3,(a.weightsExact?.count==3 || a.weightsExactWords?.count==3),a.weightsDoubleBits.count==3,
    zip(a.parents,a.parentVersions).allSatisfy({pair in pair.0>=0 && pair.0<versions.count && versions[pair.0]==pair.1}),a.targetVertex>=0,a.targetVertex<=d.count,
    a.targetVersion==(a.targetVertex==d.count ? 0:versions[a.targetVertex]+1) else {throw Failure.versions}
   if projected {
    guard ["overlayExactDoubleAndActualFloat","reinsertOrderedDoubleAndExactAuthoritativeFloat"].contains(a.kind),a.targetVertex>=l.physicalCount,
     (a.kind=="overlayExactDoubleAndActualFloat" ? a.targetVertex==d.count:a.targetVertex<l.originalRenderCount) else {throw Failure.versions}
   }
   let weights:[Q]
   if ["ordered-geometric-actions/3","ordered-geometric-actions/4-generated-slot-projection-experiment"].contains(l.schema) {
    guard let words=a.weightsExactWords,words.count==3 else {throw Failure.weights};weights=try words.map{try $0.rational()}
   } else {
    guard let exact=a.weightsExact,exact.count==3 else {throw Failure.weights};weights=try exact.map{try Self.rational($0)}
   }
   var sum=Q(0)
   for w in weights {guard w.sign>=0 else {throw Failure.weights};sum=try sum.adding(w)}
   guard sum==Q(1) else {throw Failure.weights}
   if projected {
    for (q,word) in zip(weights,a.weightsDoubleBits) {
     guard try q.toDouble().bitPattern==Self.decode(word).bitPattern else {throw Failure.weights}
    }
   }
   let newD:Vector2,newF:Vector2
   if a.kind=="overlayExactDoubleAndActualFloat" {
    newD=try Self.exactMap(a.parents,weights,d)
    if ["ordered-geometric-actions/3","ordered-geometric-actions/4-generated-slot-projection-experiment"].contains(l.schema) {
     guard let parents=a.floatParents,let expected=a.floatParentVersions,let words=a.floatWeightsExactWords,
      parents.count==3,expected.count==3,words.count==3,
      zip(parents,expected).allSatisfy({pair in pair.0>=0 && pair.0<versions.count && versions[pair.0]==pair.1}) else {throw Failure.versions}
     let fw=try words.map{try $0.rational()};var sumF=Q(0)
     for w in fw {guard w.sign>=0 else {throw Failure.weights};sumF=try sumF.adding(w)}
     guard sumF==Q(1) else {throw Failure.weights}
     newF=Self.float([try Self.exactMap(parents,fw,f)])[0]
    } else {newF=Self.float([try Self.exactMap(a.parents,weights,f)])[0]}
   } else if a.kind=="reinsertOrderedDoubleThenCastFloat" || a.kind=="reinsertOrderedDoubleAndExactAuthoritativeFloat" {
    var z=Vector2.zero
    for (i,s) in zip(a.parents,a.weightsDoubleBits) {let weight=try Self.decode(s),x=d[i].x*weight,y=d[i].y*weight;z.x=z.x+x;z.y=z.y+y}
    newD=z
    if a.kind=="reinsertOrderedDoubleAndExactAuthoritativeFloat" {
     guard ["ordered-geometric-actions/2","ordered-geometric-actions/3","ordered-geometric-actions/4-generated-slot-projection-experiment"].contains(l.schema),let parents=a.floatParents,let versionsExpected=a.floatParentVersions,
      parents.count==3,versionsExpected.count==3,
      zip(parents,versionsExpected).allSatisfy({pair in pair.0>=0 && pair.0<versions.count && versions[pair.0]==pair.1}) else {throw Failure.versions}
     let fw:[Q]
     if ["ordered-geometric-actions/3","ordered-geometric-actions/4-generated-slot-projection-experiment"].contains(l.schema) {
      guard let words=a.floatWeightsExactWords,words.count==3 else {throw Failure.weights};fw=try words.map{try $0.rational()}
     } else {
      guard let exact=a.floatWeightsExact,exact.count==3 else {throw Failure.weights};fw=try exact.map{try Self.rational($0)}
     }
     var sumF=Q(0)
     for weight in fw {guard weight.sign>=0 else {throw Failure.weights};sumF=try sumF.adding(weight)}
     guard sumF==Q(1) else {throw Failure.weights}
     newF=Self.float([try Self.exactMap(parents,fw,f)])[0]
    } else {newF=Self.float([z])[0]}
   } else {throw Failure.input}
   guard HoleGeometryKernel.finite(newD),HoleGeometryKernel.finite(newF) else {throw Failure.arithmetic}
   if projected && baseline {
    guard let dw=a.worldDoubleBits,let fw=a.worldFloatBits,
     Self.same([newD],try Self.points([dw])),Self.same([newF],try Self.points([fw])) else {throw Failure.binding}
   }
   if a.targetVertex==d.count {d.append(newD);f.append(newF);versions.append(a.targetVersion)}
   else {d[a.targetVertex]=newD;f[a.targetVertex]=newF;versions[a.targetVertex]=a.targetVersion}
   if projected && baseline,let p=projection {
    for r in p.retirements where r.actionIndex==actionIndex {
     guard r.vertex==a.targetVertex,let uv=l.constructionUVBits,let uf=l.constructionUVFloatBits,let floatParents=a.floatParents,let floatWords=a.floatWeightsExactWords else {throw Failure.binding}
     try p.validateRetirement(r,world:d,floatWorld:f,uv:Self.points(uv),floatUV:Self.points(uf),parents:a.parents,weights:weights,floatParents:floatParents,floatWeights:floatWords.map{try $0.rational()},work:&projectionWork)
    }
   }
  }
  if projected {
   guard let p=projection,versions==l.finalVersions,d.count==p.constructionCount else {throw Failure.versions}
   if baseline {
    guard let cd=l.constructionWorldDoubleBits,let cf=l.constructionWorldFloatBits,
     Self.same(d,try Self.points(cd)),Self.same(f,try Self.points(cf)) else {throw Failure.binding}
   }
   return try p.project(f,work:&projectionWork)
  }
  return f
 }
#else
 private func replay(_ l:Lineage,_ delta:[SIMD2<Float>])throws->[Vector2] {
  let initialD=try Self.points(l.initialWorldDoubleBits),initialF=try Self.points(l.initialWorldFloatBits)
  guard ["ordered-geometric-actions/1","ordered-geometric-actions/2","ordered-geometric-actions/3"].contains(l.schema),delta.count==l.originalRenderCount,initialD.count==delta.count,initialF.count==delta.count,l.initialVersions==Array(repeating:0,count:delta.count),l.actions.count<=128 else {throw Failure.input}
  var d=[Vector2](),f=[Vector2](),versions=l.initialVersions
  for i in delta.indices {
   d.append(initialD[i]+Vector2(x:Double(delta[i].x),y:Double(delta[i].y)))
   let p=SIMD2(Float(initialF[i].x),Float(initialF[i].y))+delta[i]
   f.append(Vector2(x:Double(p.x),y:Double(p.y)))
  }
  for a in l.actions {
   guard a.parents.count==3,a.parentVersions.count==3,(a.weightsExact?.count==3 || a.weightsExactWords?.count==3),a.weightsDoubleBits.count==3,
    zip(a.parents,a.parentVersions).allSatisfy({pair in pair.0>=0 && pair.0<versions.count && versions[pair.0]==pair.1}),a.targetVertex>=0,a.targetVertex<=d.count,
    a.targetVersion==(a.targetVertex==d.count ? 0:versions[a.targetVertex]+1) else {throw Failure.versions}
   let weights:[Q]
   if l.schema=="ordered-geometric-actions/3" {
    guard let words=a.weightsExactWords,words.count==3 else {throw Failure.weights};weights=try words.map{try $0.rational()}
   } else {
    guard let exact=a.weightsExact,exact.count==3 else {throw Failure.weights};weights=try exact.map{try Self.rational($0)}
   }
   var sum=Q(0)
   for w in weights {guard w.sign>=0 else {throw Failure.weights};sum=try sum.adding(w)}
   guard sum==Q(1) else {throw Failure.weights}
   let newD:Vector2,newF:Vector2
   if a.kind=="overlayExactDoubleAndActualFloat" {
    newD=try Self.exactMap(a.parents,weights,d)
    if l.schema=="ordered-geometric-actions/3" {
     guard let parents=a.floatParents,let expected=a.floatParentVersions,let words=a.floatWeightsExactWords,
      parents.count==3,expected.count==3,words.count==3,
      zip(parents,expected).allSatisfy({pair in pair.0>=0 && pair.0<versions.count && versions[pair.0]==pair.1}) else {throw Failure.versions}
     let fw=try words.map{try $0.rational()};var sumF=Q(0)
     for w in fw {guard w.sign>=0 else {throw Failure.weights};sumF=try sumF.adding(w)}
     guard sumF==Q(1) else {throw Failure.weights}
     newF=Self.float([try Self.exactMap(parents,fw,f)])[0]
    } else {newF=Self.float([try Self.exactMap(a.parents,weights,f)])[0]}
   } else if a.kind=="reinsertOrderedDoubleThenCastFloat" || a.kind=="reinsertOrderedDoubleAndExactAuthoritativeFloat" {
    var z=Vector2.zero
    for (i,s) in zip(a.parents,a.weightsDoubleBits) {let weight=try Self.decode(s),x=d[i].x*weight,y=d[i].y*weight;z.x=z.x+x;z.y=z.y+y}
    newD=z
    if a.kind=="reinsertOrderedDoubleAndExactAuthoritativeFloat" {
     guard ["ordered-geometric-actions/2","ordered-geometric-actions/3"].contains(l.schema),let parents=a.floatParents,let versionsExpected=a.floatParentVersions,
      parents.count==3,versionsExpected.count==3,
      zip(parents,versionsExpected).allSatisfy({pair in pair.0>=0 && pair.0<versions.count && versions[pair.0]==pair.1}) else {throw Failure.versions}
     let fw:[Q]
     if l.schema=="ordered-geometric-actions/3" {
      guard let words=a.floatWeightsExactWords,words.count==3 else {throw Failure.weights};fw=try words.map{try $0.rational()}
     } else {
      guard let exact=a.floatWeightsExact,exact.count==3 else {throw Failure.weights};fw=try exact.map{try Self.rational($0)}
     }
     var sumF=Q(0)
     for weight in fw {guard weight.sign>=0 else {throw Failure.weights};sumF=try sumF.adding(weight)}
     guard sumF==Q(1) else {throw Failure.weights}
     newF=Self.float([try Self.exactMap(parents,fw,f)])[0]
    } else {newF=Self.float([z])[0]}
   } else {throw Failure.input}
   guard HoleGeometryKernel.finite(newD),HoleGeometryKernel.finite(newF) else {throw Failure.arithmetic}
   if a.targetVertex==d.count {d.append(newD);f.append(newF);versions.append(a.targetVersion)}
   else {d[a.targetVertex]=newD;f[a.targetVertex]=newF;versions[a.targetVertex]=a.targetVersion}
  }
  return f
 }
#endif
 private static func onSegment(_ p:Vector2,_ a:Vector2,_ b:Vector2)->Bool {
  abs(det(a,b,p))<=1e-12*hypot(b.x-a.x,b.y-a.y) && min(a.x,b.x)-1e-12<=p.x && p.x<=max(a.x,b.x)+1e-12 && min(a.y,b.y)-1e-12<=p.y && p.y<=max(a.y,b.y)+1e-12
 }
 private static func intersects(_ a:Vector2,_ b:Vector2,_ c:Vector2,_ d:Vector2)throws->Bool {
  if max(a.x,b.x)+1e-12<min(c.x,d.x) || max(c.x,d.x)+1e-12<min(a.x,b.x) || max(a.y,b.y)+1e-12<min(c.y,d.y) || max(c.y,d.y)+1e-12<min(a.y,b.y) {return false}
  if onSegment(a,c,d) || onSegment(b,c,d) || onSegment(c,a,b) || onSegment(d,a,b) {return true}
  let s1=try HoleV2Dyadic.sign(a,b,c),s2=try HoleV2Dyadic.sign(a,b,d),s3=try HoleV2Dyadic.sign(c,d,a),s4=try HoleV2Dyadic.sign(c,d,b)
  return s1*s2<0 && s3*s4<0
 }
 private static func location(_ p:Vector2,_ polygon:[Vector2])->Int {
  var inside=false
  for i in polygon.indices {let a=polygon[i],b=polygon[(i+1)%polygon.count]
   if onSegment(p,a,b) {return 0}
   if (a.y>p.y) != (b.y>p.y),p.x<a.x+(p.y-a.y)/(b.y-a.y)*(b.x-a.x) {inside.toggle()}
  };return inside ? 1:-1
 }
 private func sharedDP(_ r:[Int],_ arrays:[[Vector2]],_ stats:inout Stats)throws->[[Int]] {
  let k=r.count;guard k>=3,k<=policy.maximumRing else {throw Failure.ringBudget}
  var allowed=Array(repeating:Array(repeating:false,count:k),count:k),dp=[Edge:[[Int]]]()
  for i in 0..<k {for j in (i+1)..<k {
   if j==i+1 || (i==0 && j==k-1) {allowed[i][j]=true;continue}
   var good=true
   for ps in arrays {let a=ps[r[i]],b=ps[r[j]];try charge(&stats);stats.diagonalRepresentationChecks += 1
    if Self.location((a+b)*0.5,r.map{ps[$0]}) != 1 {good=false;break}
    for e in Self.edges(r) {try charge(&stats);if [r[i],r[j]].contains(e.a) || [r[i],r[j]].contains(e.b) {continue};if try Self.intersects(a,b,ps[e.a],ps[e.b]) {good=false;break}}
    if !good {break}
   };allowed[i][j]=good
  }}
  for i in 0..<(k-1) {dp[Edge(a:i,b:i+1)]=[]}
  for length in 2..<k {for i in 0..<(k-length) {let j=i+length
   for m in (i+1)..<j {
    try charge(&stats);stats.dpCandidates += 1;guard stats.dpCandidates<=policy.maximumDP else {throw Failure.dpBudget}
    guard let left=dp[Edge(a:i,b:m)],let right=dp[Edge(a:m,b:j)],allowed[i][m],allowed[m][j],allowed[i][j] else {continue}
    let t=[r[i],r[m],r[j]];var good=true
    for ps in arrays {if Self.det(ps[t[0]],ps[t[1]],ps[t[2]])<=PreparedApprovedHoleGeometry.areaTolerance {good=false;break};if try HoleV2Dyadic.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)<=0 {good=false;break}}
    if good {dp[Edge(a:i,b:j)]=left+right+[t];break}
   }
  }}
  guard let out=dp[Edge(a:0,b:k-1)] else {throw Failure.noSharedTriangulation};return out
 }
 private static func qpoint(_ p:Vector2)throws->Point {Point(x:try Q(exactly:p.x),y:try Q(exactly:p.y))}
 private static func qdet(_ a:Point,_ b:Point,_ c:Point)throws->Q {
  let x1=try b.x.subtracting(a.x),y1=try b.y.subtracting(a.y),x2=try c.x.subtracting(a.x),y2=try c.y.subtracting(a.y)
  return try x1.multiplied(by:y2).subtracting(y1.multiplied(by:x2))
 }
 private static func pointLess(_ a:Point,_ b:Point)throws->Bool {let x=try a.x.compared(to:b.x);if x != 0 {return x<0};return try a.y.compared(to:b.y)<0}
 private func insert(_ vertex:Int,_ mesh:inout Mesh,_ triangles:[[Int]],_ stats:inout Stats)throws->[[Int]] {
  let p=mesh.uv[vertex],uf=Self.float(mesh.uv),pf=uf[vertex]
  var hits=[(Int,[Int],[Int])](),floatHits=[(Int,[Int],[Int])]()
  for (i,t) in triangles.enumerated() {
   try charge(&stats,2)
   let a=mesh.uv[t[0]],b=mesh.uv[t[1]],c=mesh.uv[t[2]]
   let signs=[try HoleV2Dyadic.sign(a,b,p),try HoleV2Dyadic.sign(b,c,p),try HoleV2Dyadic.sign(c,a,p)]
   if signs.min()!>=0 {hits.append((i,t,signs))}
   let fa=uf[t[0]],fb=uf[t[1]],fc=uf[t[2]]
   let floatSigns=[try HoleV2Dyadic.sign(fa,fb,pf),try HoleV2Dyadic.sign(fb,fc,pf),try HoleV2Dyadic.sign(fc,fa,pf)]
   if floatSigns.min()!>=0 {floatHits.append((i,t,floatSigns))}
  }
  stats.doubleUVFaceTests += triangles.count;stats.floatUVFaceTests += triangles.count
  guard let first=hits.first,let floatFirst=floatHits.first else {throw Failure.uvPointOutside}
  guard hits.count<=2,floatHits.count<=2 else {throw Failure.uvPointNonunique}
  let t=first.1,a=try Self.qpoint(mesh.uv[t[0]]),b=try Self.qpoint(mesh.uv[t[1]]),c=try Self.qpoint(mesh.uv[t[2]]),qp=try Self.qpoint(p),den=try Self.qdet(a,b,c)
  let qs=[try Self.qdet(qp,b,c).divided(by:den),try Self.qdet(a,qp,c).divided(by:den),try Self.qdet(a,b,qp).divided(by:den)]
  var sum=Q(0)
  for q in qs {guard q.sign>=0,try q.compared(to:Q(1))<=0 else {throw Failure.weights};sum=try sum.adding(q)}
  guard sum==Q(1) else {throw Failure.weights}
  var z=Vector2.zero,roundedWeights=[Double]()
  for (v,q) in zip(t,qs) {let weight=try q.toDouble(),x=mesh.w[v].x*weight,y=mesh.w[v].y*weight;z.x=z.x+x;z.y=z.y+y;roundedWeights.append(weight)}
  guard HoleGeometryKernel.finite(z) else {throw Failure.arithmetic}
  // Authoritative Float positions follow their own exact Float-UV containing triangle.
  let ft=floatFirst.1,fa=try Self.qpoint(uf[ft[0]]),fb=try Self.qpoint(uf[ft[1]]),fc=try Self.qpoint(uf[ft[2]]),fqp=try Self.qpoint(pf),fden=try Self.qdet(fa,fb,fc)
  guard fden.sign>0 else {throw Failure.insertGeometry}
  let fqs=[try Self.qdet(fqp,fb,fc).divided(by:fden),try Self.qdet(fa,fqp,fc).divided(by:fden),try Self.qdet(fa,fb,fqp).divided(by:fden)]
  var fsum=Q(0),fx=Q(0),fy=Q(0)
  for (v,q) in zip(ft,fqs) {
   guard q.sign>=0,try q.compared(to:Q(1))<=0 else {throw Failure.insertGeometry};fsum=try fsum.adding(q)
   fx=try fx.adding(Q(exactly:mesh.f[v].x).multiplied(by:q));fy=try fy.adding(Q(exactly:mesh.f[v].y).multiplied(by:q))
  }
  guard fsum==Q(1) else {throw Failure.insertGeometry}
  let fz=Self.float([Vector2(x:try fx.toDouble(),y:try fy.toDouble())])[0]
  guard HoleGeometryKernel.finite(fz) else {throw Failure.arithmetic}
  mesh.w[vertex]=z;mesh.f[vertex]=fz
  var removed=Set(hits.map{$0.0});let floatRemoved=Set(floatHits.map{$0.0});var new=[[Int]]()
  func localFan()throws->([Int],[[Int]]) {
   guard removed.count<=policy.maximumInsertionFaces else {throw Failure.insertUnionBudget}
   try charge(&stats,3*removed.count)
   let r=try ring(removed,triangles:triangles)
   guard r.count<=policy.maximumInsertionRing else {throw Failure.insertUnionBudget}
   guard !r.contains(vertex) else {throw Failure.duplicateUV}
   guard Set(removed.flatMap{triangles[$0]})==Set(r) else {throw Failure.insertGeometry}
   return (r,Self.edges(r).map{[$0.a,$0.b,vertex]})
  }
  if removed==floatRemoved {
   for (_,t,signs) in hits {
    let zeros=signs.indices.filter{signs[$0]==0};guard zeros.count<=1 else {throw Failure.duplicateUV}
    if let j=zeros.first {let a=t[j],b=t[(j+1)%3],c=t[(j+2)%3];new += [[a,vertex,c],[vertex,b,c]]}
    else {guard hits.count==1 else {throw Failure.uvOverlap};new += [[t[0],t[1],vertex],[t[1],t[2],vertex],[t[2],t[0],vertex]]}
   }
  } else {
   removed.formUnion(floatRemoved);let (_,fan)=try localFan();new=fan
   stats.containingTriangleUnions += 1
  }
  func failedEdges(_ children:[[Int]])throws->[Edge] {
   var failed=Set<Edge>()
   for ps in [mesh.w,mesh.f,mesh.uv,uf] {for t in children {
    var bad=Self.det(ps[t[0]],ps[t[1]],ps[t[2]])<=PreparedApprovedHoleGeometry.areaTolerance
    if !bad {bad=try HoleV2Dyadic.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)<=0}
    if bad {
     let old=t.filter{$0 != vertex};guard old.count==2 else {throw Failure.insertGeometry};failed.insert(Edge(a:old[0],b:old[1]).undirected)
    }
   }}
   return failed.sorted{$0.a==$1.a ? $0.b<$1.b:$0.a<$1.a}
  }
  try charge(&stats,4*new.count)
  var badEdges=try failedEdges(new)
  while !badEdges.isEmpty {
   var added=Set<Int>()
   for edge in badEdges {
    var incident=[Int]()
    for (i,t) in triangles.enumerated() {try charge(&stats);stats.insertionNeighborFaceTests += 1;if t.contains(edge.a) && t.contains(edge.b) {incident.append(i)}}
    guard incident.count==2 else {throw Failure.insertGeometry}
    added.formUnion(Set(incident).subtracting(removed))
   }
   guard !added.isEmpty else {throw Failure.insertGeometry}
   removed.formUnion(added);let (_,fan)=try localFan();new=fan
   stats.insertionChildEdgeExpansionRounds += 1
   try charge(&stats,4*new.count)
   badEdges=try failedEdges(new)
  }
  guard stats.insertedVertices.count<policy.maximumInsertions else {throw Failure.insertBudget};stats.insertedVertices.append(vertex)
  return triangles.enumerated().filter{!removed.contains($0.offset)}.map{$0.element}+new
 }
 private static func positive(_ p:[Vector2],_ t:[Int])throws->Bool {
  try det(p[t[0]],p[t[1]],p[t[2]])>1e-18 && HoleV2Dyadic.sign(p[t[0]],p[t[1]],p[t[2]],minus:1e-18)>0
 }
 private func ring(_ faces:Set<Int>,triangles:[[Int]])throws->[Int] {
  var es=Set<Edge>()
  for i in faces.sorted() {for e in Self.edges(triangles[i]) {if es.remove(e.reversed) != nil {continue};guard es.insert(e).inserted else {throw Failure.nonmanifold}}}
  guard es.count>=3,Set(es.map{$0.a}).count==es.count else {throw Failure.nonDisk}
  let next=Dictionary(uniqueKeysWithValues:es.map{($0.a,$0.b)})
  var r=[next.keys.min()!]
  while r.count<es.count {guard let v=next[r.last!],!r.contains(v) else {throw Failure.nonDisk};r.append(v)}
  guard next[r.last!]==r[0] else {throw Failure.nonDisk};return r
 }
 private func regions(_ selected:Set<Int>,_ adjacency:[Set<Int>],_ stats:inout Stats)throws->[Set<Int>] {
  var remaining=selected,out=[Set<Int>]()
  while let start=remaining.min() {
   var pending=[start],seen=Set<Int>()
   while let face=pending.popLast() {
    try charge(&stats)
    if !seen.insert(face).inserted {continue}
    pending.append(contentsOf:adjacency[face].intersection(selected).subtracting(seen).sorted().reversed())
   }
   remaining.subtract(seen);out.append(seen)
  };return out
 }
 private func ringDomain(_ r:[Int],_ ps:[Vector2],_ stats:inout Stats)throws {
  guard r.count>=3,r.count<=policy.maximumRing else {throw Failure.ringBudget}
  var area=0.0
  for e in Self.edges(r) {try charge(&stats);area += Self.det(ps[r[0]],ps[e.a],ps[e.b])/2}
  guard area>PreparedApprovedHoleGeometry.areaTolerance else {throw Failure.boundaryWinding}
  for i in r.indices {
   try charge(&stats)
   let p=ps[r[i]],prev=ps[r[(i+r.count-1)%r.count]],next=ps[r[(i+1)%r.count]]
   guard hypot(p.x-next.x,p.y-next.y)>1e-12,!Self.onSegment(next,prev,p),!Self.onSegment(prev,p,next) else {throw Failure.boundaryDegenerate}
  }
  let es=Self.edges(r)
  for i in es.indices {let a=es[i]
   for b in es.dropFirst(i+1) {
    if a.a==b.b || a.b==b.a {continue}
    try charge(&stats)
    if try Self.intersects(ps[a.a],ps[a.b],ps[b.a],ps[b.b]) {throw Failure.boundaryCrossing}
   }
  }
 }
 private func visualStar(_ mesh:inout Mesh,_ triangles:[[Int]],_ physicalCount:Int)throws->([[Int]],[Int],Stats) {
  var stats=Stats()
  try charge(&stats,triangles.count)
  let bad=try triangles.indices.filter{try !Self.positive(mesh.f,triangles[$0])}
  if bad.isEmpty {return (triangles,[],stats)}
  let targets=Set(bad.flatMap{triangles[$0]}.filter{$0>=physicalCount})
#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK
  guard !targets.isEmpty else {throw PhysicalSmoothingCandidateFailure.noInteriorTargets(stats)}
#else
  guard !targets.isEmpty else {throw Failure.insertGeometry}
#endif
#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK && BALLOON_SELECTED_HOLE_MIXED_PHYSICAL_SMOOTHING_RAW_FALLBACK
  // The old all-physical case already exited above. A mixed invalid set can
  // also contain an immutable physical face that interior repair cannot fix.
  if bad.contains(where:{triangles[$0].allSatisfy{$0<physicalCount}}) {
   throw PhysicalSmoothingCandidateFailure.immutablePhysicalFaceInMixedSet(stats)
  }
#endif
  try charge(&stats,triangles.count)
  var selected=Set(triangles.indices.filter{!targets.isDisjoint(with:triangles[$0])})
  var edgeFaces=[Edge:[Int]](),adjacency=Array(repeating:Set<Int>(),count:triangles.count)
  for (i,t) in triangles.enumerated() {for e in Self.edges(t) {try charge(&stats);edgeFaces[e.undirected,default:[]].append(i)}}
  var exterior=Set<Int>()
  for faces in edgeFaces.values {
   try charge(&stats)
   guard faces.count<=2 else {throw Failure.nonmanifold}
   if faces.count==1 {exterior.insert(faces[0])}
   if faces.count==2 {adjacency[faces[0]].insert(faces[1]);adjacency[faces[1]].insert(faces[0])}
  }
  let before=mesh.f,allFaces=Set(triangles.indices)
  var components=[Set<Int>]()
  for growth in 0...policy.maximumGrowth {
   for island in try regions(allFaces.subtracting(selected),adjacency,&stats) where island.isDisjoint(with:exterior) {
    selected.formUnion(island);stats.enclosedFaces += island.count
   }
   guard selected.count<=policy.maximumFaces else {throw Failure.faceBudget}
   components=try regions(selected,adjacency,&stats)
   guard components.count<=policy.maximumComponents else {throw Failure.componentBudget}
   var added=Set<Int>()
   for faces in components {
    try charge(&stats,3*faces.count)
    let r=try ring(faces,triangles:triangles)
    guard r.count<=policy.maximumRing else {throw Failure.ringBudget}
    do {for ps in [mesh.w,mesh.f,mesh.uv] {try ringDomain(r,ps,&stats)}}
    catch Failure.boundaryCrossing {
     let es=Self.edges(r)
     for ps in [mesh.w,mesh.f,mesh.uv] {for i in es.indices {let a=es[i]
      for b in es.dropFirst(i+1) {
       if Set([a.a,a.b,b.a,b.b]).count<4 {continue}
       try charge(&stats);stats.witnessPairTests += 1
       if try !Self.intersects(ps[a.a],ps[a.b],ps[b.a],ps[b.b]) {continue}
       for e in [a,b] {
        if e.a<physicalCount && e.b<physicalCount {continue}
        added.formUnion(Set(edgeFaces[e.undirected,default:[]]).subtracting(selected))
       }
      }
     }}
    }
   }
   if added.isEmpty {break}
   guard growth<policy.maximumGrowth else {throw Failure.growthBudget}
   selected.formUnion(added);stats.growthRounds += 1
  }
  stats.selectedFaces=selected.count
  var replacement=[[Int]](),allInterior=Set<Int>()
  for faces in components {
   try charge(&stats,3*faces.count)
   let r=try ring(faces,triangles:triangles),vertices=Set(faces.flatMap{triangles[$0]}),interior=vertices.subtracting(r).sorted()
   guard interior.count<=policy.maximumInteriorPerComponent,interior.allSatisfy({$0>=physicalCount}) else {throw Failure.insertBudget}
   for ps in [mesh.w,mesh.f,mesh.uv] {try ringDomain(r,ps,&stats)}
   var local=try sharedDP(r,[mesh.w,mesh.f,mesh.uv],&stats)
   guard stats.insertedVertices.count+interior.count<=policy.maximumInsertions else {throw Failure.insertBudget}
   for v in interior {local=try insert(v,&mesh,local,&stats)}
   replacement.append(contentsOf:local);allInterior.formUnion(interior)
  }
  let out=triangles.enumerated().filter{!selected.contains($0.offset)}.map(\.element)+replacement
  try charge(&stats,3*(triangles.count+out.count))
  let physicalEdges=Set(triangles.flatMap{Self.edges($0)}.filter{max($0.a,$0.b)<physicalCount}.map(\.undirected))
  let afterEdges=Set(out.flatMap{Self.edges($0)}.map(\.undirected))
  guard physicalEdges.isSubset(of:afterEdges) else {throw Failure.physicalMutation}
  let changed=mesh.f.indices.filter{!Self.same([before[$0]],[mesh.f[$0]])}
  guard Set(changed).isSubset(of:allInterior),Self.same(Array(before.prefix(physicalCount)),Array(mesh.f.prefix(physicalCount))) else {throw Failure.physicalMutation}
  return (out,changed,stats)
 }

 private static func catmull(_ p0:SIMD2<Float>,_ p1:SIMD2<Float>,_ p2:SIMD2<Float>,_ p3:SIMD2<Float>,_ t:Float)->SIMD2<Float> {
  let t2=t*t,t3=t2*t,c0=p1*2,c1=p2-p0,c2=(p0*2-p1*5)+p2*4-p3,c3=p1*3-p0-p2*3+p3
  return (((c0+c1*t)+c2*t2)+c3*t3)*0.5
 }
 private func subdivide(_ input:[BalloonMeshBuffers.Vertex],_ triangles:[[Int]],_ loops:[[Int]])throws->([BalloonMeshBuffers.Vertex],[[Int]],[[Int]],[[Int]]) {
  var vertices=input,byEdge=[Edge:[Int]](),owners=[Edge:Int](),parameters=[Int:Float]()
  for t in triangles {for e in Self.edges(t) {owners[e,default:0]+=1}}
  for loop in loops {for k in loop.indices {
   let i=loop[k],j=loop[(k+1)%loop.count],edge=Edge(a:i,b:j)
   guard owners[edge]==1,byEdge[edge]==nil else {throw Failure.nonmanifold}
   let p0=loop[(k+loop.count-1)%loop.count],p3=loop[(k+2)%loop.count]
   for step in 1...3 {
    let t=Float(step)/4,id=vertices.count;byEdge[edge,default:[]].append(id);parameters[id]=t
    let a=input[i],b=input[j]
    vertices.append(.init(position:Self.catmull(input[p0].position,a.position,b.position,input[p3].position,t),uv:a.uv+(b.uv-a.uv)*t,lambda:a.lambda+(b.lambda-a.lambda)*t,boundaryDistance:0,regionShape:a.regionShape+(b.regionShape-a.regionShape)*t))
   }
  }}
  func good(_ t:[Int])throws->Bool {
   for field in [t.map{vertices[$0].position},t.map{vertices[$0].uv}] {
    let ps=field.map{Vector2(x:Double($0.x),y:Double($0.y))}
    if try !Self.positive(ps,[0,1,2]) {return false}
   };return true
  }
  func fan(_ p:[Int])->[[Int]] {(1..<(p.count-1)).map{[p[0],p[$0],p[$0+1]]}}
  func localDP(_ p:[Int])throws->[[Int]]? {
   guard p.count<=12 else {throw Failure.ringBudget}
   var dp=[Edge:[[Int]]]()
   for i in 0..<(p.count-1) {dp[Edge(a:i,b:i+1)]=[]}
   for length in 2..<p.count {for i in 0..<(p.count-length) {let j=i+length
    for k in (i+1)..<j {let t=[p[i],p[k],p[j]]
     if let left=dp[Edge(a:i,b:k)],let right=dp[Edge(a:k,b:j)],try good(t) {dp[Edge(a:i,b:j)]=left+right+[t];break}
    }
   }};return dp[Edge(a:0,b:p.count-1)]
  }
  var output=[[Int]](),linear=[[Int]]()
  for tri in triangles {
   let split=(0..<3).filter{byEdge[Edge(a:tri[$0],b:tri[($0+1)%3])] != nil}
   if split.isEmpty {output.append(tri);continue}
   let preferred=split.count==1 ? (split[0]+2)%3:0
   func polygon(_ start:Int)->[Int] {var p=[Int]();for offset in 0..<3 {let k=(start+offset)%3,e=Edge(a:tri[k],b:tri[(k+1)%3]);p.append(e.a);p += byEdge[e,default:[]]};return p}
   var selected:[[Int]]?
   for start in [preferred]+(0..<3).filter({$0 != preferred}) {let candidate=fan(polygon(start));if try candidate.allSatisfy({try good($0)}) {selected=candidate;break}}
   if selected==nil {selected=try localDP(polygon(preferred))}
   if selected==nil {
    for edge in split {let i=tri[edge],j=tri[(edge+1)%3];linear.append([i,j]);for id in byEdge[Edge(a:i,b:j),default:[]] {vertices[id].position=input[i].position+(input[j].position-input[i].position)*parameters[id]!}}
    selected=try localDP(polygon(preferred))
   }
   guard let selected else {throw Failure.noSharedTriangulation};output += selected
  }
  let finalLoops=loops.map{loop -> [Int] in var out=[Int]();for edge in Self.edges(loop) {out.append(edge.a);out += byEdge[edge,default:[]]};return out}
  return (vertices,output,finalLoops,linear)
 }
 func make(vertices:[BalloonMeshBuffers.Vertex],indices:[UInt32],asset:BalloonMeshAsset,lineage:Lineage,contacts:Set<Int> = [])throws->Output {
  guard policy.maximumFaces>0,policy.maximumFaces<=128,policy.maximumRing>=3,policy.maximumRing<=64,
        policy.maximumDP>0,policy.maximumDP<=100000,policy.maximumInsertions>0,policy.maximumInsertions<=64,
        policy.maximumInteriorPerComponent>0,policy.maximumInteriorPerComponent<=16,policy.maximumComponents>0,policy.maximumComponents<=16,
        policy.maximumGrowth>=0,policy.maximumGrowth<=8,policy.maximumInsertionFaces>0,policy.maximumInsertionFaces<=4,
        policy.maximumInsertionRing>=3,policy.maximumInsertionRing<=6,policy.maximumWork>=0,policy.maximumWork<=2_000_000 else {throw Failure.input}
  guard vertices.count<=4096,indices.count%3==0,indices.count<=24576,indices.allSatisfy({Int($0)<vertices.count}),
        vertices.allSatisfy({[$0.position.x,$0.position.y,$0.uv.x,$0.uv.y,$0.lambda,$0.boundaryDistance,$0.regionShape].allSatisfy(\.isFinite)}) else {throw Failure.input}
  let source=vertices.map{Vector2(x:Double($0.position.x),y:Double($0.position.y))},uv=vertices.map{Vector2(x:Double($0.uv.x),y:Double($0.uv.y))}
  var triangles=[[Int]]()
  triangles.reserveCapacity(indices.count/3)
  for offset in stride(from:0,to:indices.count,by:3) {
   let a:Int=Int(indices[offset]),b:Int=Int(indices[offset+1]),c:Int=Int(indices[offset+2])
   triangles.append([a,b,c])
  }
  guard lineage.physicalCount==asset.vertexCount,lineage.originalRenderCount==asset.vertexCount+asset.interior.meanValueWeights.count,
        triangles==lineage.triangles,Self.same(source,try Self.points(lineage.finalWorldFloatBits)),Self.same(uv,try Self.points(lineage.UVFloatBits)),
        Self.same(source,try replay(lineage,Array(repeating:.zero,count:lineage.originalRenderCount))) else {throw Failure.binding}
  let boundary=try SelectedHoleVisualBoundaryPrototype.boundary(vertices:vertices,asset:asset,nozzle:Set(asset.nozzle.vertices),contacts:contacts)
  let positions=try replay(lineage,boundary.initialCoordinateDisplacements)
#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK
  let loops=asset.loops.map{Array($0.start..<($0.start+$0.count))}
  var final=vertices,finalTriangles=triangles,finalLoops=loops,linear=[[Int]](),changed=[Int](),repairWork=Stats()
#if BALLOON_SELECTED_HOLE_MIXED_PHYSICAL_SMOOTHING_RAW_FALLBACK
  do {
   var mesh=Mesh(w:positions,f:positions,uv:uv)
   let (remapped,changedCandidate,work)=try visualStar(&mesh,triangles,asset.vertexCount)
   var smoothed=vertices
   for i in smoothed.indices {smoothed[i].position=SIMD2(Float(mesh.f[i].x),Float(mesh.f[i].y))}
   (final,finalTriangles,finalLoops,linear)=try subdivide(smoothed,remapped,loops)
   changed=changedCandidate;repairWork=work
  } catch PhysicalSmoothingCandidateFailure.noInteriorTargets(let work) {
   // Keep the bound, zero-replayed current input exactly. No subdivision, mesh
   // repair or prior-frame reuse. Both certificates below remain mandatory.
   repairWork=work;repairWork.certifiedRawFallback=true
  } catch PhysicalSmoothingCandidateFailure.immutablePhysicalFaceInMixedSet(let work) {
   repairWork=work;repairWork.certifiedRawFallback=true;repairWork.mixedPhysicalRawFallback=true
  }
#else
  do {
   var mesh=Mesh(w:positions,f:positions,uv:uv)
   let (remapped,changedCandidate,work)=try visualStar(&mesh,triangles,asset.vertexCount)
   var smoothed=vertices
   for i in smoothed.indices {smoothed[i].position=SIMD2(Float(mesh.f[i].x),Float(mesh.f[i].y))}
   (final,finalTriangles,finalLoops,linear)=try subdivide(smoothed,remapped,loops)
   changed=changedCandidate;repairWork=work
  } catch PhysicalSmoothingCandidateFailure.noInteriorTargets(let work) {
   // Keep the bound, zero-replayed current input exactly. No subdivision, mesh
   // repair or prior-frame reuse. Both certificates below remain mandatory.
   repairWork=work;repairWork.certifiedRawFallback=true
  }
#endif
#else
  var mesh=Mesh(w:positions,f:positions,uv:uv)
  let (remapped,changed,repairWork)=try visualStar(&mesh,triangles,asset.vertexCount)
  let loops=asset.loops.map{Array($0.start..<($0.start+$0.count))}
  var smoothed=vertices
  for i in smoothed.indices {smoothed[i].position=SIMD2(Float(mesh.f[i].x),Float(mesh.f[i].y))}
  var (final,finalTriangles,finalLoops,linear)=try subdivide(smoothed,remapped,loops)
#endif
  let worldCertificate=try SelectedHoleFinalVisualCertificate.check(points:final.map(\.position),triangles:finalTriangles,loops:finalLoops)
  let uvCertificate=try SelectedHoleFinalVisualCertificate.check(points:final.map(\.uv),triangles:finalTriangles,loops:finalLoops)
  let finalIndices=finalTriangles.flatMap{$0.map{UInt32($0)}}
  let normals=try SelectedHoleVisualBoundaryPrototype.normals(vertices:final,indices:finalIndices)
  for i in final.indices {final[i].inPlaneNormal=normals[i]}
  // This digest includes the unchanged input and every semantic submitted field,
  // final dynamic index, explicit loop ID and the separately named visual policy.
#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK && BALLOON_SELECTED_HOLE_MIXED_PHYSICAL_SMOOTHING_RAW_FALLBACK
  let domain=repairWork.mixedPhysicalRawFallback ? Self.certifiedMixedRawPolicyIdentity:(repairWork.certifiedRawFallback ? Self.certifiedRawPolicyIdentity:"selected-hole-final-visual/3-resource-envelope-r3|approved2+6|versioned-geometric-replay|witness128-64-16-64-16-8|exact-Float-insert4-6|dynamic-level2|NOT_VISUALLY_ACCEPTED")
  var data=Data(domain.utf8)
#elseif BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK
  let domain=repairWork.certifiedRawFallback ? Self.certifiedRawPolicyIdentity:"selected-hole-final-visual/3-resource-envelope-r3|approved2+6|versioned-geometric-replay|witness128-64-16-64-16-8|exact-Float-insert4-6|dynamic-level2|NOT_VISUALLY_ACCEPTED"
  var data=Data(domain.utf8)
#elseif BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
  var data=Data("selected-hole-final-visual/3-resource-envelope-r3|approved2+6|versioned-geometric-replay|witness128-64-16-64-16-8|exact-Float-insert4-6|dynamic-level2|NOT_VISUALLY_ACCEPTED".utf8)
#else
  var data=Data("selected-hole-final-visual/2|approved2+6|versioned-geometric-replay|witness128-64-16-64-16-8|exact-Float-insert4-6|dynamic-level2|NOT_VISUALLY_ACCEPTED".utf8)
#endif
  func append(_ u:UInt64) {for s in stride(from:56,through:0,by:-8) {data.append(UInt8(truncatingIfNeeded:u>>s))}}
  for array in [vertices,final] {append(UInt64(array.count));for v in array {for x in [v.position.x,v.position.y,v.uv.x,v.uv.y,v.lambda,v.regionShape,v.boundaryDistance,v.inPlaneNormal.x,v.inPlaneNormal.y] {append(UInt64(x.bitPattern))}}}
  append(UInt64(finalIndices.count));for i in finalIndices {append(UInt64(i))}
  for loop in finalLoops {append(UInt64(loop.count));for i in loop {append(UInt64(i))}}
  let digest=SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
  return Output(vertices:final,indices:finalIndices,loops:finalLoops,changedVisualInterior:changed,linearEdges:linear,digest:digest,worldCertificate:worldCertificate,uvCertificate:uvCertificate,repairWork:repairWork)
 }
}
#endif
