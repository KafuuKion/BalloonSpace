#if (BALLOON_SELECTED_HOLE_CHART_DIAGNOSTIC_CPU_V2) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
import CryptoKit
struct SelectedHoleIndependentChartRealizer {
 typealias Q = BoundedRational
 enum Failure: Error, Equatable {
  case input, geometry, attributes, atlas, arithmetic, nonmanifold, nonDisk
  case faceBudget, ringBudget, insertBudget, cavityBudget, growthBudget, dpBudget, insertUnionBudget
  case overlayPairBudget, overlayCellBudget, overlayVertexBudget, overlayTriangleBudget
  case semanticCap, physicalInterior, physicalMutation, capRemoved, noGrowth
#if BALLOON_SELECTED_HOLE_BATCHED_CAVITY_GROWTH_EXPERIMENT || BALLOON_DONUT_PRODUCT_PREPARATION
  case batchedGrowthWorkBudget
#endif
  case noSharedTriangulation, insertGeometry, uvPointOutside, uvPointNonunique, duplicateUV, uvOverlap, weights
  case canonicalCell, canonicalMapNonunique, diskIncidence, diskBoundaryEuler, overlayRepresentation, overlayPartition
 }
 enum Phase: String { case ringValidation, witnessExpansion, sharedDP, sharedInsertion, overlay, overlayInsertion }
 struct Policy: Equatable {
  let maximumFaces=384, maximumRing=96, maximumInsertions=128, maximumCavities=16, maximumGrowth=8, maximumDP=500000
  let maximumInsertionFaces=4, maximumInsertionRing=6
  let maximumPairs=16384, maximumCells=1024, maximumNewVertices=384, maximumReplacementTriangles=1536
  let attributeVersion="original-atlas-vertex-resampling-no-raster-equivalence/2"
  var identity:String {
   let base="selected-hole-compatible-cavity-first-valid/6-detached-resource-envelope-r3|NOT_VISUALLY_ACCEPTED|faces384-ring96-inserts128-cavities16-growth8-dp500000|pairs16384-cells1024-new384-tri1536|rational4096-temporary8193-RNE|canonical=(i,i*i)|ordered-products-and-adds|Float=actual-MCV,reinsert-exact-Float-UV-and-world-via-Double,Steiner-exact-Float-ring-via-Double|UVFloat=cast|ringValidator=OrientedBoundaryDomain|reinsertion=bounded-rational|cellCorners12|growth=witness-adjacent-original-interior-star-enclosed-nonphysical-completion|insertion=shared-containing-union-invalid-child-edge-expansion-faces4-ring6|completion=indexed-monotonic-seed-unique-push|failure=explicit-local-only|\(attributeVersion)"
#if BALLOON_SELECTED_HOLE_BATCHED_CAVITY_GROWTH_EXPERIMENT || BALLOON_DONUT_PRODUCT_PREPARATION
   let scheduled=base+"|EXPERIMENT-batched-cavity-growth/1-global8-witness142848-starIncidences8x3F-starVertices8xInterior-enclosureScansPushes8xF-edges8x3F-snapshot-union-revalidate"
#if BALLOON_SELECTED_HOLE_GENERATED_SLOT_PROJECTION_EXPERIMENT || BALLOON_DONUT_PRODUCT_PREPARATION
   return scheduled+"|EXPERIMENT-generated-steiner-exact-FloatUV-substitution/1-faces6-ring6-output-projection/1|EXPERIMENT-generic-coarse-world-successor/1-one-global-retry-three-edges-exact-quality-shared-work500000-pairs16384-cells1024-attemptVertices384-emittedTriangles1536"
#else
   return scheduled
#endif
#else
#if BALLOON_SELECTED_HOLE_GENERATED_SLOT_PROJECTION_EXPERIMENT || BALLOON_DONUT_PRODUCT_PREPARATION
   return base+"|EXPERIMENT-generated-steiner-exact-FloatUV-substitution/1-faces6-ring6-output-projection/1"
#else
   return base
#endif
#endif
  }
 }
 struct Sample: Equatable { let face:Int, vertices:[Int], weights:[Double], uv:Vector2 }
 struct Region: Equatable {
  let faces:[Int], ring:[Int], originalInterior:[Int], method:String, fallback:String?
  let stage1Minimums:[Double], worldTriangles:[[Int]], uvTriangles:[[Int]]
 }
 struct EnclosedCompletion: Equatable {let selectedBefore:Int,faceVisits:Int,filledFaces:[Int],selectedAfter:Int}
 struct InsertionUnion: Equatable {let vertex:Int,doubleTriangles:[Int],floatTriangles:[Int],removedTriangles:[Int],ring:[Int],replacementTriangles:Int}
 struct ExpansionRound: Equatable {let badEdges:[[Int]],added:[Int],removed:[Int],ring:[Int]}
 struct InsertionExpansion: Equatable {let vertex:Int,rounds:[ExpansionRound]}
 struct Stats: Equatable {
  var enclosedFaceCompletion=[EnclosedCompletion](), containingTriangleUnions=[InsertionUnion](), insertionChildEdgeExpansions=[InsertionExpansion]()
  var doubleUVFaceTests=0,floatUVFaceTests=0,insertionNeighborFaceTests=0
  var projectionAliasVertexTests=0,projectionStarFaceTests=0,projectionCertificateFaceTests=0
  var projectionWork=SelectedHoleGeneratedSlotProjection.Work()
  var enclosedSeedScans=0,enclosedPendingPushes=0,enclosedEdgeChecks=0
  var originalBadFaces=[Int](), dpCandidates=0, diagonalRepresentationChecks=0, growthRounds=0
  var insertedVertices=[Int](), regions=[Region](), selectedFaceCounts=[Int]()
  var witnessPairTests=0, witnessStarVertexVisits=0, witnessStarFaceVisits=0
#if BALLOON_SELECTED_HOLE_BATCHED_CAVITY_GROWTH_EXPERIMENT || BALLOON_DONUT_PRODUCT_PREPARATION
  var batchRingValidationAttempts=0,batchFailedComponentCounts=[Int]()
#endif
  var selectorWork=0,overlayVertexAttempts=0,emittedOverlayTriangles=0
  var computationalLimit=500000
  var successorFailureTriangle=[Int](),successorFailureRepresentation:Int?=nil
  var successorUsed=false,successorSourceFace:Int?=nil,successorEdge=[Int](),successorOldQuality="",successorNewQuality=""
  var overlayPairTests=0, overlayCells=0, newVertices=0, removedFaces=0
  var changedOriginalVertices=[Int](), maximumOriginalDisplacement=0.0
 }
 private struct Mesh {
  var w:[Vector2],f:[Vector2],uv:[Vector2],versions:[Int],actions=[SelectedHoleGeometricLineage.Action]()
  var retirements=[SelectedHoleGeneratedSlotProjection.Retirement]()
  init(w:[Vector2],f:[Vector2],uv:[Vector2]) {self.w=w;self.f=f;self.uv=uv;self.versions=Array(repeating:0,count:w.count)}
 }
 private struct Point: Hashable { let x:Q,y:Q }
 private struct Edge: Hashable { let a:Int,b:Int; var reversed:Self{Self(a:b,b:a)}; var undirected:Self{a<b ? self:reversed} }
 private struct Topology { let byVertex:[Set<Int>], byEdge:[Edge:[Int]], adjacent:[Set<Int>] }
 let prepared:PreparedApprovedHoleGeometry
 let policy=Policy()

 private var c:PreparedApprovedHoleGeometry.Content {prepared.content}
 private let physical:OrientedBoundaryDomain, body:OrientedBoundaryDomain, nozzle:OrientedBoundaryDomain
 private let boundaryEdges:Set<HoleGeometryKernel.Edge>
 private let topology:Topology
 // Pure original-atlas proofs, owned by this immutable prepared geometry.
 // These minima confer no current physical or publication authority.
 private let originalUVMinimums:[Double]
 // Coordinate-free theorem only. Exact directed connectivity and counts bind it;
 // aggregate receipt statistics never authorize a hit.
 private struct ExactTopologyProof {
  let triangles:[[Int]],boundary:Set<HoleGeometryKernel.Edge>,boundaryCount:Int,totalCount:Int
  func matches(_ triangles:[[Int]],boundary:Set<HoleGeometryKernel.Edge>,boundaryCount:Int,totalCount:Int)->Bool {
   self.boundaryCount==boundaryCount && self.totalCount==totalCount && self.triangles==triangles && self.boundary==boundary
  }
 }
 private let originalTopologyProof:ExactTopologyProof?
 init(_ p:PreparedApprovedHoleGeometry)throws {
  prepared=p;let c=p.content,loops=c.loops.map{Array($0.start..<($0.start+$0.count))}
  guard loops.count==2 else {throw Failure.input}
  physical=try OrientedBoundaryDomain(outer:loops[0],holes:[loops[1]])
  body=try OrientedBoundaryDomain(outer:Array(2..<(loops[0].count-2)),holes:[loops[1]])
  nozzle=try OrientedBoundaryDomain(outer:c.nozzleMembers)
  boundaryEdges=Set(loops.flatMap{ids in ids.indices.map{HoleGeometryKernel.Edge(a:ids[$0],b:ids[($0+1)%ids.count])}})
  topology=Self.setup(c.mapping.triangles,c.mapping.uv.count)
  var constructorTopologyProof:ExactTopologyProof?=nil
  originalUVMinimums=[
   try Self.certify(c.mapping.uv,c.mapping.triangles,uv:true,content:c,policy:Policy(),physical:physical,body:body,nozzle:nozzle,boundaryEdges:boundaryEdges,topologyProof:&constructorTopologyProof),
   try Self.certify(Self.float(c.mapping.uv),c.mapping.triangles,uv:true,content:c,policy:Policy(),physical:physical,body:body,nozzle:nozzle,boundaryEdges:boundaryEdges,topologyProof:&constructorTopologyProof)
  ]
  originalTopologyProof=constructorTopologyProof
 }
 private static func float(_ p:[Vector2])->[Vector2] {p.map{Vector2(x:Double(Float($0.x)),y:Double(Float($0.y)))}}
 private static func det(_ a:Vector2,_ b:Vector2,_ c:Vector2)->Double {(b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)}
 private static func edges(_ ring:[Int])->[Edge] {ring.indices.map{Edge(a:ring[$0],b:ring[($0+1)%ring.count])}}
 private static func same(_ a:Vector2,_ b:Vector2)->Bool {a.x.bitPattern==b.x.bitPattern && a.y.bitPattern==b.y.bitPattern}
 private static func setup(_ ts:[[Int]],_ count:Int)->Topology {
  var byVertex=Array(repeating:Set<Int>(),count:count),byEdge=[Edge:[Int]](),adjacent=Array(repeating:Set<Int>(),count:ts.count)
  for (i,t) in ts.enumerated() {for v in t {byVertex[v].insert(i)};for e in edges(t) {byEdge[e.undirected,default:[]].append(i)}}
  for fs in byEdge.values {for i in fs {adjacent[i].formUnion(fs.filter{$0 != i})}}
  return Topology(byVertex:byVertex,byEdge:byEdge,adjacent:adjacent)
 }
 private func certify(_ p:[Vector2],_ triangles:[[Int]],uv:Bool,topologyProof:inout ExactTopologyProof?,faceProof:SameCallFaceSigns?=nil,representation:Representation?=nil)throws->Double {
  try Self.certify(p,triangles,uv:uv,content:c,policy:policy,physical:physical,body:body,nozzle:nozzle,boundaryEdges:boundaryEdges,topologyProof:&topologyProof,faceProof:faceProof,representation:representation)
 }
 private static func certify(_ p:[Vector2],_ triangles:[[Int]],uv:Bool,content c:PreparedApprovedHoleGeometry.Content,policy:Policy,physical:OrientedBoundaryDomain,body:OrientedBoundaryDomain,nozzle:OrientedBoundaryDomain,boundaryEdges:Set<HoleGeometryKernel.Edge>,topologyProof:inout ExactTopologyProof?,faceProof:SameCallFaceSigns?=nil,representation:Representation?=nil)throws->Double {
  guard p.count>=c.frames.standard.count,p.count<=c.mapping.uv.count+policy.maximumNewVertices,p.allSatisfy(HoleGeometryKernel.finite),triangles.count<=c.mapping.triangles.count+policy.maximumReplacementTriangles else {throw Failure.input}
  if topologyProof?.matches(triangles,boundary:boundaryEdges,boundaryCount:c.frames.standard.count,totalCount:p.count) != true {
   _=try HoleGeometryKernel.validateTopology(triangles,boundary:boundaryEdges,boundaryCount:c.frames.standard.count,totalCount:p.count)
   topologyProof=ExactTopologyProof(triangles:triangles,boundary:boundaryEdges,boundaryCount:c.frames.standard.count,totalCount:p.count)
  }
  try physical.validate(in:p,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)
  if !uv {for d in [body,nozzle] {try d.validate(in:p,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)}}
  let reuseSigns = !uv && representation.map { faceProof?.matches(p,triangles,representation:$0,threshold:PreparedApprovedHoleGeometry.areaTolerance) == true } == true
  var minimum=Double.infinity,sum=0.0
  for t in triangles {let a=Self.det(p[t[0]],p[t[1]],p[t[2]]);guard a.isFinite,a>PreparedApprovedHoleGeometry.areaTolerance,try (reuseSigns || HoleV2Dyadic.sign(p[t[0]],p[t[1]],p[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)>0) else {throw Failure.geometry};minimum=min(minimum,a);sum += a*0.5}
  let area=try physical.signedMeasure(in:p).area
  guard abs(sum-area)<=PreparedApprovedHoleGeometry.partitionTolerance else {throw Failure.geometry};return minimum
 }
 private enum Representation {case world,localFloat}
 private struct SameCallFaceSigns {
  let world:[Vector2],localFloat:[Vector2],triangles:[[Int]],thresholdBits:UInt64
  private func samePoints(_ a:[Vector2],_ b:[Vector2])->Bool {
   a.count==b.count && zip(a,b).allSatisfy {SelectedHoleIndependentChartRealizer.same($0,$1)}
  }
  func matchingFinalPair(_ world:[Vector2],_ localFloat:[Vector2],_ triangles:[[Int]],threshold:Double=PreparedApprovedHoleGeometry.areaTolerance)->Bool {
   thresholdBits==threshold.bitPattern && self.triangles==triangles && samePoints(self.world,world) && samePoints(self.localFloat,localFloat)
  }
  func matches(_ points:[Vector2],_ triangles:[[Int]],representation:Representation,threshold:Double)->Bool {
   thresholdBits==threshold.bitPattern && self.triangles==triangles && samePoints(representation == .world ? world:localFloat,points)
  }
 }
 private struct OriginalFaceScan {let badFaces:[Int],positiveSigns:SameCallFaceSigns?}
 private func badFaces(_ mesh:Mesh)throws->OriginalFaceScan {
  var out=[Int]()
  for (i,t) in c.mapping.triangles.enumerated() {
   var bad=false
   for ps in [mesh.w,mesh.f] {if Self.det(ps[t[0]],ps[t[1]],ps[t[2]])<=PreparedApprovedHoleGeometry.areaTolerance {bad=true;break};if try HoleV2Dyadic.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)<=0 {bad=true;break}}
   if bad {out.append(i)}
  };return OriginalFaceScan(badFaces:out,positiveSigns:out.isEmpty ? SameCallFaceSigns(world:mesh.w,localFloat:mesh.f,triangles:c.mapping.triangles,thresholdBits:PreparedApprovedHoleGeometry.areaTolerance.bitPattern):nil)
 }
 private func regions(_ selected:Set<Int>)->[Set<Int>] {
  var remaining=selected,out=[Set<Int>]()
  while let first=remaining.min() {var pending=[first],seen=Set<Int>()
   while let i=pending.popLast() {if !seen.insert(i).inserted {continue};pending += topology.adjacent[i].intersection(selected).subtracting(seen).sorted(by:>)}
   remaining.subtract(seen);out.append(seen)
  };return out
 }
 private func ring(_ faces:Set<Int>)throws->[Int] {try ring(faces,triangles:c.mapping.triangles)}
 private func ring(_ faces:Set<Int>,triangles:[[Int]])throws->[Int] {
  var es=Set<Edge>()
  for i in faces.sorted() {for e in Self.edges(triangles[i]) {if es.remove(e.reversed) != nil {continue};guard es.insert(e).inserted else {throw Failure.nonmanifold}}}
  guard !es.isEmpty,Set(es.map{$0.a}).count==es.count else {throw Failure.nonDisk}
  let next=Dictionary(uniqueKeysWithValues:es.map{($0.a,$0.b)})
  var r=[next.keys.min()!]
  while r.count<es.count {guard let v=next[r.last!],!r.contains(v) else {throw Failure.nonDisk};r.append(v)}
  guard next[r.last!]==r[0] else {throw Failure.nonDisk};return r
 }
 private func ringDomain(_ r:[Int],_ ps:[Vector2])throws->Double {
  let domain=try OrientedBoundaryDomain(outer:r)
  try domain.validate(in:ps,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)
  return try domain.signedMeasure(in:ps).area
 }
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
 // Observation only. SharedDP's predicates, search order and original error survive
 private func sharedDP(_ r:[Int],_ arrays:[[Vector2]],_ stats:inout Stats)throws->[[Int]] {
  let k=r.count;guard k>=3,k<=policy.maximumRing else {throw Failure.ringBudget}
  var allowed=Array(repeating:Array(repeating:false,count:k),count:k),dp=[Edge:[[Int]]]()
  for i in 0..<k {for j in (i+1)..<k {
   if j==i+1 || (i==0 && j==k-1) {allowed[i][j]=true;continue}
   var good=true
   for ps in arrays {let a=ps[r[i]],b=ps[r[j]];stats.diagonalRepresentationChecks += 1
    if Self.location((a+b)*0.5,r.map{ps[$0]}) != 1 {good=false;break}
    for e in Self.edges(r) {if [r[i],r[j]].contains(e.a) || [r[i],r[j]].contains(e.b) {continue};if try Self.intersects(a,b,ps[e.a],ps[e.b]) {good=false;break}}
    if !good {break}
   };allowed[i][j]=good
  }}
  for i in 0..<(k-1) {dp[Edge(a:i,b:i+1)]=[]}
  for length in 2..<k {for i in 0..<(k-length) {let j=i+length
   for m in (i+1)..<j {
    guard stats.selectorWork<=stats.computationalLimit,stats.dpCandidates<stats.computationalLimit-stats.selectorWork else {throw Failure.dpBudget};stats.dpCandidates += 1
    guard let left=dp[Edge(a:i,b:m)],let right=dp[Edge(a:m,b:j)],allowed[i][m],allowed[m][j],allowed[i][j] else {continue}
    let t=[r[i],r[m],r[j]];var good=true
    for ps in arrays {if Self.det(ps[t[0]],ps[t[1]],ps[t[2]])<=PreparedApprovedHoleGeometry.areaTolerance {good=false;break};if try HoleV2Dyadic.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)<=0 {good=false;break}}
    if good {dp[Edge(a:i,b:j)]=left+right+[t];break}
   }
  }}
  guard let out=dp[Edge(a:0,b:k-1)] else {throw Failure.noSharedTriangulation};return out
 }
 private func diskCertificate(_ r:[Int],_ triangles:[[Int]],_ mesh:Mesh,representations:[[Vector2]]?=nil,onDeterminantFailure:((Int,Int)->Void)?=nil)throws->[Double] {
  let boundary=Set(Self.edges(r));var incidence=[Edge:[Edge]](),used=Set<Int>()
  for t in triangles {used.formUnion(t);for e in Self.edges(t) {incidence[e.undirected,default:[]].append(e)}}
  var exposed=Set<Edge>()
  for es in incidence.values {if es.count==1 {exposed.insert(es[0])}else {guard es.count==2,es[0]==es[1].reversed else {throw Failure.diskIncidence}}}
  guard exposed==boundary,used.count-incidence.count+triangles.count==1 else {throw Failure.diskBoundaryEuler}
  var minimums=[Double]()
  for (representation,ps) in (representations ?? [mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)]).enumerated() {
   let area=try ringDomain(r,ps);var minimum=Double.infinity,sum=0.0
   for (ordinal,t) in triangles.enumerated() {let value=Self.det(ps[t[0]],ps[t[1]],ps[t[2]]);guard value>PreparedApprovedHoleGeometry.areaTolerance,try HoleV2Dyadic.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)>0 else {onDeterminantFailure?(representation,ordinal);throw Failure.overlayRepresentation};minimum=min(minimum,value);sum += value/2}
   guard abs(sum-area)<=PreparedApprovedHoleGeometry.partitionTolerance else {throw Failure.overlayPartition};minimums.append(minimum)
  };return minimums
 }
 private func reserveSelector(_ amount:Int,_ stats:inout Stats)throws {
  guard amount>=0,stats.selectorWork<=stats.computationalLimit,stats.dpCandidates<=stats.computationalLimit-stats.selectorWork,
   amount<=stats.computationalLimit-stats.selectorWork-stats.dpCandidates else {throw Failure.dpBudget}
  stats.selectorWork += amount
 }
 private func permitGrowth(_ error:Error)throws {
  guard let e=error as? OrientedBoundaryDomain.Failure else {throw error}
  switch e {case .wrongWinding,.zeroEdge,.crossingOrTouching,.holeOutsideOuter,.nonpositiveArea:return;default:throw error}
 }
 private func witnessNeighbors(_ r:[Int],_ mesh:Mesh,_ selected:Set<Int>,_ cap:Edge,_ n:Int,_ stats:inout Stats)throws->Set<Int> {
  let es=Self.edges(r);var added=Set<Int>()
  for ps in [mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)] {
   for i in es.indices {let a=es[i]
    for j in (i+1)..<es.count {let b=es[j]
     if a.a==b.b || a.b==b.a {continue}
     stats.witnessPairTests += 1
     if try !Self.intersects(ps[a.a],ps[a.b],ps[b.a],ps[b.b]) {continue}
     for edge in [a,b] where edge.undirected != cap {
      added.formUnion(Set(topology.byEdge[edge.undirected] ?? []).subtracting(selected))
     }
    }
   }
  }
  added=Set(added.filter{!(Self.edges(c.mapping.triangles[$0]).map{$0.undirected}.contains(cap) && !Set(topology.byEdge[cap] ?? []).intersection(selected).isEmpty)})
  let vertices=Set(added.flatMap{c.mapping.triangles[$0]}).filter{$0>=n}
  stats.witnessStarVertexVisits += vertices.count
  for v in vertices.sorted() {
   stats.witnessStarFaceVisits += topology.byVertex[v].count
   added.formUnion(topology.byVertex[v])
  }
  if !added.isEmpty {
   let candidate=selected.union(added),count=c.mapping.triangles.count
   var queued=Array(repeating:false,count:count),filled=Set<Int>(),visits=0
   for i in candidate {queued[i]=true}
   // Each original face is seeded/scanned once and enqueued at most once.
   // Exactly three original edge checks per visited face; no repeated set-min scan.
   for seed in 0..<count {
    stats.enclosedSeedScans += 1
    if queued[seed] {continue}
    queued[seed]=true;var pending=[seed],component=[Int](),protected=false
    stats.enclosedPendingPushes += 1
    while let i=pending.popLast() {
     component.append(i);visits += 1
     if c.mapping.triangles[i].contains(where:{$0<n}) {protected=true}
     for edge in Self.edges(c.mapping.triangles[i]) {
      stats.enclosedEdgeChecks += 1
      let key=edge.undirected,incident=topology.byEdge[key] ?? []
      if key==cap || incident.count==1 {protected=true}
      for neighbor in incident where !queued[neighbor] {
       queued[neighbor]=true;pending.append(neighbor);stats.enclosedPendingPushes += 1
      }
     }
    }
    if !protected {filled.formUnion(component)}
   }
   added.formUnion(filled)
   stats.enclosedFaceCompletion.append(.init(selectedBefore:selected.count,faceVisits:visits,filledFaces:filled.sorted(),selectedAfter:selected.union(added).count))
  }
  return added
 }
#if BALLOON_SELECTED_HOLE_BATCHED_CAVITY_GROWTH_EXPERIMENT || BALLOON_DONUT_PRODUCT_PREPARATION
 // One global growth round: collect witnesses from a snapshot of all failed
 // components, then deduplicate the star/enclosed passes. No per-component rounds.
 private func batchWitnessNeighbors(_ rings:[[Int]],failedFaces:Set<Int>,_ mesh:Mesh,_ selected:Set<Int>,_ cap:Edge,_ n:Int,_ stats:inout Stats)throws->Set<Int> {
  let count=c.mapping.triangles.count
  let maximumPairTests=policy.maximumGrowth * 4 * policy.maximumRing * (policy.maximumRing-3) / 2
  let maximumStarFaces=policy.maximumGrowth * 3 * count
  let maximumStarVertices=policy.maximumGrowth * (c.mapping.uv.count-n)
  let maximumEnclosedFaces=policy.maximumGrowth * count,maximumEnclosedEdges=policy.maximumGrowth * 3 * count
  var added=Set<Int>()
  for r in rings {
   guard r.count<=policy.maximumRing else {throw Failure.ringBudget}
   let es=Self.edges(r)
   for ps in [mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)] {
    for i in es.indices {let a=es[i]
     for j in (i+1)..<es.count {let b=es[j]
      if a.a==b.b || a.b==b.a {continue}
      guard stats.witnessPairTests<maximumPairTests else {throw Failure.batchedGrowthWorkBudget}
      stats.witnessPairTests += 1
      if try !Self.intersects(ps[a.a],ps[a.b],ps[b.a],ps[b.b]) {continue}
      for edge in [a,b] where edge.undirected != cap {
       added.formUnion(Set(topology.byEdge[edge.undirected] ?? []).subtracting(selected))
      }
     }
    }
   }
  }
  added=Set(added.filter{!(Self.edges(c.mapping.triangles[$0]).map{$0.undirected}.contains(cap) && !Set(topology.byEdge[cap] ?? []).intersection(selected).isEmpty)})
  let hadWitnesses = !added.isEmpty
  // The original empty-witness interior-star fallback is also charged. The
  // aggregate failed face set is used only when no component yielded a witness.
  let seeds=hadWitnesses ? added:failedFaces
  let vertices=Set(seeds.flatMap{c.mapping.triangles[$0]}).filter{$0>=n}
  guard vertices.count<=maximumStarVertices-stats.witnessStarVertexVisits else {throw Failure.batchedGrowthWorkBudget}
  stats.witnessStarVertexVisits += vertices.count
  for v in vertices.sorted() {
   let visits=topology.byVertex[v].count
   guard visits<=maximumStarFaces-stats.witnessStarFaceVisits else {throw Failure.batchedGrowthWorkBudget}
   stats.witnessStarFaceVisits += visits
   added.formUnion(topology.byVertex[v])
  }
  if hadWitnesses {
   guard count<=maximumEnclosedFaces-stats.enclosedSeedScans else {throw Failure.batchedGrowthWorkBudget}
   let candidate=selected.union(added)
   var queued=Array(repeating:false,count:count),filled=Set<Int>(),visits=0
   for i in candidate {queued[i]=true}
   for seed in 0..<count {
    stats.enclosedSeedScans += 1
    if queued[seed] {continue}
    guard stats.enclosedPendingPushes<maximumEnclosedFaces else {throw Failure.batchedGrowthWorkBudget}
    queued[seed]=true;var pending=[seed],component=[Int](),protected=false
    stats.enclosedPendingPushes += 1
    while let i=pending.popLast() {
     component.append(i);visits += 1
     if c.mapping.triangles[i].contains(where:{$0<n}) {protected=true}
     for edge in Self.edges(c.mapping.triangles[i]) {
      guard stats.enclosedEdgeChecks<maximumEnclosedEdges else {throw Failure.batchedGrowthWorkBudget}
      stats.enclosedEdgeChecks += 1
      let key=edge.undirected,incident=topology.byEdge[key] ?? []
      if key==cap || incident.count==1 {protected=true}
      for neighbor in incident where !queued[neighbor] {
       guard stats.enclosedPendingPushes<maximumEnclosedFaces else {throw Failure.batchedGrowthWorkBudget}
       queued[neighbor]=true;pending.append(neighbor);stats.enclosedPendingPushes += 1
      }
     }
    }
    if !protected {filled.formUnion(component)}
   }
   added.formUnion(filled)
   stats.enclosedFaceCompletion.append(.init(selectedBefore:selected.count,faceVisits:visits,filledFaces:filled.sorted(),selectedAfter:selected.union(added).count))
  }
  return added
 }
#endif
 // Only this source file can issue a static-source token; no caller-supplied arrays.
 final class MaterialSource {
  let uv:[Vector2],atlas:[[Int]],distance:[Float]
  let resource:String,reference:String
  let physicalCount:Int
  let schema:UInt64=1,conversion:UInt64=1
  fileprivate init(_ p:PreparedApprovedHoleGeometry)throws {
   resource=p.preparationReceipt.resourceSHA256;reference=p.referenceIdentity;physicalCount=p.content.frames.standard.count
   for value in [resource,reference] {
    var count=0
    for byte in value.utf8 {
     guard count<64,(byte>=48 && byte<=57)||(byte>=97 && byte<=102) else {throw Failure.input}
     count += 1
    }
    guard count==64 else {throw Failure.input}
   }
   uv=p.content.mapping.uv;atlas=p.content.mapping.triangles
   distance=p.content.mapping.boundaryDistance.map{Float($0)}
  }
 }
 // Publication-side bounded declaration check; does not create source/geometry/owner authority.
 @discardableResult static func authenticateSourceDeclaration(_ g:Geometry,source:MaterialSource?,resource:String,reference:String,schema:UInt64,conversion:UInt64)throws->Int {
  guard g.patches.count<=16 else {throw Failure.input}
  let reservation=560+8*g.patches.count
  var remaining=reservation
  remaining-=48 // fixed checks and iterator terminal reads, charged before work
  guard let source=source, source === g.source, schema==1,conversion==1,
        source.schema==schema,source.conversion==conversion,
        source.uv.count==g.logicalUV.count,source.distance.count==g.logicalWorld.count,
        source.atlas.count==g.originalAtlasTriangles.count else {throw Failure.input}
  for patch in g.patches {guard remaining>=8 else{throw Failure.input};remaining-=8;guard patch.materialProof.source === source else{throw Failure.input}}
  func equal64(_ a:String,_ b:String)throws {
   var ai=a.utf8.makeIterator(),bi=b.utf8.makeIterator()
   for _ in 0..<64 {
    guard remaining>=4 else{throw Failure.input};remaining-=4
    guard let av=ai.next(),let bv=bi.next(),av==bv else{throw Failure.input}
   }
   guard ai.next()==nil,bi.next()==nil else{throw Failure.input}
  }
  try equal64(source.resource,resource);try equal64(source.reference,reference)
  return reservation
 }
 // Diagnostic declaration authentication against the already-issued immutable geometry.
 // No second Geometry or proof is issued; at most16/384/128/96 declared elements.
 static func authenticatePatchDeclaration(_ g:Geometry,ordinal:Int,worldStart:Int,uvStart:Int,ring:[Int],selectedFaces:[Int],omitted:[Int])throws->Int {
  guard g.validated,g.patches.indices.contains(ordinal),ring.count<=96,selectedFaces.count<=384,omitted.count<=128 else{throw Failure.input}
  let p=g.patches[ordinal],reservation=64+8*(ring.count+selectedFaces.count+omitted.count)
  guard p.validated,p.ordinal==ordinal,p.worldStart==worldStart,p.uvStart==uvStart,p.ring==ring,p.selectedFaces==selectedFaces,p.omitted==omitted else{throw Failure.input}
  return reservation
 }
 static let constructionVersion=ChartComputationalCapacity.constructionVersion
 var identity:String {ChartComputationalCapacity.constructionIdentity}
 enum DrawTriangleOwner:Equatable {case atlas(face:Int),patch(ordinal:Int,worldFace:Int)}
 struct Patch {
  let ordinal:Int,worldStart:Int,uvStart:Int,ringStart:Int
  let selectedFaces:[Int],omitted:[Int],ring:[Int],worldSource:[[Int]],uvSource:[[Int]]
  let materialProof:ChartMaterialProof.Proof
  fileprivate let validated:Bool
 }
 private struct PatchDraft {
  let ordinal:Int,worldStart:Int,uvStart:Int,ringStart:Int
  let selectedFaces:[Int],omitted:[Int],ring:[Int],worldSource:[[Int]],uvSource:[[Int]]
 }
 private struct PatchBookkeeping {
  let limit:Int
  var spent=0
  mutating func take(_ n:Int)throws {guard n>=0,n<=limit,spent<=limit-n else{throw Failure.dpBudget};spent+=n}
 }
 struct Geometry {
  let source:MaterialSource
  let boundary:[Vector2],logicalWorld:[Vector2],logicalUV:[Vector2],logicalLocalFloat:[Vector2]
  let origin:Vector2,drawWorld:[Vector2],drawLocalFloat:[Vector2]
  let maximumPhysicalReconstructionError:Q,maximumLogicalReconstructionError:Q
  let triangles:[[Int]],drawToLogical:[Int],logicalToDraw:[Int],drawSource:[Int],originalAtlasTriangles:[[Int]]
  let selectedFaces:[Int],omitted:[Int],allRingIndices:[Int],worldSource:[[Int]],uvSource:[[Int]]
  let patches:[Patch],drawOwners:[DrawTriangleOwner]
  let stats:Stats,work:Int,worldMinimums:[Double],uvMinimums:[Double]
  let capacity:ChartComputationalCapacity.Capacity,hashEscrow:Int,hashExecuted:Bool
  let patchBookkeepingReserved:Int,patchBookkeepingSpent:Int
  let reference:String,policy:String,digest:String,provenance:Data
  fileprivate let validated:Bool
 }
 struct LogicalAttributes {
  let lambda:[Float],regionShape:[Float],boundaryDistance:[Float],digest:String
 }
 struct FailureReceipt:Error,CustomStringConvertible,CustomDebugStringConvertible {
  let underlying:Error;let reason:String,nativeDP:Int,nativeReservation:Int,sharedUsed:Int,encodingBytes:Int
  let materialPhases:[ChartMaterialProof.PhaseReport],completedProofs:[ChartMaterialProof.Proof],activePatch:Int?
  let nativeCertificatesPassed:Bool,capacityLimit:Int,capacityBookkeeping:Int,hashEscrow:Int,hashExecuted:Bool
  let patchBookkeepingReserved:Int,patchBookkeepingSpent:Int
  var completedProof:ChartMaterialProof.Proof? {completedProofs.count==1 ? completedProofs[0]:nil}
  var description:String {"chart_construction_refusal(\(reason), shared=\(sharedUsed), bytes=\(encodingBytes))"}
  var debugDescription:String {description}
 }
 func realizeChart(_ boundary:[Vector2])throws->Geometry {
        // BEGIN inner physical observation: physical.chart-realize
        let innerPhysicalObservation = NC7PerformanceObservation.begin("physical.chart-realize")
        defer { NC7PerformanceObservation.end(innerPhysicalObservation) }
        // END inner physical observation

  guard boundary.count==c.frames.standard.count,!boundary.isEmpty,boundary.count<=4096,c.mapping.uv.count<=4096,c.mapping.triangles.count<=8192,boundary.allSatisfy(HoleGeometryKernel.finite) else {throw Failure.input}
  var initialShared=0
  let capacity=try ChartComputationalCapacity.issue(N:c.mapping.uv.count,P:boundary.count,A:c.mapping.triangles.count,constructionVersion:Self.constructionVersion,identity:identity,sharedUsed:&initialShared)
  var stats=Stats(),nativeCertificatesPassed=false,hashEscrow=0,hashExecuted=false
  var patchBookkeeping=PatchBookkeeping(limit:0),patchReservation=0
  var activePatch:Int?=nil
  stats.selectorWork=initialShared;stats.computationalLimit=capacity.limit
  do {
  let initial=HoleGeometryKernel.map(boundary,mapping:c.mapping,float:false),n=boundary.count,N=c.mapping.uv.count,F=c.mapping.triangles.count
  try reserveSelector(64*N+32*n+512,&stats)
  let ox=try Q(exactly:boundary.map{$0.x}.min()!).adding(Q(exactly:boundary.map{$0.x}.max()!)).divided(by:Q(2)).toDouble()
  let oy=try Q(exactly:boundary.map{$0.y}.min()!).adding(Q(exactly:boundary.map{$0.y}.max()!)).divided(by:Q(2)).toDouble()
  let origin=Vector2(x:ox,y:oy);guard HoleGeometryKernel.finite(origin) else {throw Failure.arithmetic}
  let qx=try Q(exactly:ox),qy=try Q(exactly:oy)
  var physicalError=Q(0),logicalError=Q(0)
  let local=try initial.enumerated().map{index,p -> Vector2 in
   let x=try Q(exactly:p.x).subtracting(qx).toDouble(),y=try Q(exactly:p.y).subtracting(qy).toDouble()
   let rounded=Vector2(x:Double(Float(x)),y:Double(Float(y)));guard HoleGeometryKernel.finite(rounded) else {throw Failure.arithmetic}
   for (value,originQ,source) in [(rounded.x,qx,p.x),(rounded.y,qy,p.y)] {
    let difference=try Q(exactly:value).adding(originQ).subtracting(Q(exactly:source))
    let absolute=difference.sign<0 ? difference.negated():difference
    if try absolute.compared(to:logicalError)>0 {logicalError=absolute}
    if index<n,try absolute.compared(to:physicalError)>0 {physicalError=absolute}
   }
   return rounded
  }
  for ps in [boundary,Array(local.prefix(n))] {for domain in [physical,body,nozzle] {try domain.validate(in:ps,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)}}
  let mesh=Mesh(w:initial,f:local,uv:c.mapping.uv),cap=Edge(a:c.bodyFluidCap.a,b:c.bodyFluidCap.b).undirected
  let originalFaceScan=try badFaces(mesh)
  stats.originalBadFaces=originalFaceScan.badFaces
  var selected=Set(stats.originalBadFaces)
  var prepared=[(Set<Int>,[Int],[Int])]()
  if !selected.isEmpty {
   for i in selected.sorted() {for v in c.mapping.triangles[i] where v>=n {selected.formUnion(topology.byVertex[v])}}
#if BALLOON_SELECTED_HOLE_BATCHED_CAVITY_GROWTH_EXPERIMENT || BALLOON_DONUT_PRODUCT_PREPARATION
   for growth in 0...policy.maximumGrowth {
    stats.growthRounds=growth;guard selected.count<=policy.maximumFaces else {throw Failure.faceBudget}
    guard Set(topology.byEdge[cap] ?? []).intersection(selected).count<=1 else {throw Failure.semanticCap}
    let rs=regions(selected);guard rs.count<=policy.maximumCavities else {throw Failure.cavityBudget};stats.selectedFaceCounts.append(selected.count);prepared=[];var failed=[Set<Int>](),failedRings=[[Int]]()
    for faces in rs {
     do {
      let r=try ring(faces);guard r.count<=policy.maximumRing else {throw Failure.ringBudget}
      guard stats.batchRingValidationAttempts<(policy.maximumGrowth+1)*policy.maximumCavities else {throw Failure.batchedGrowthWorkBudget}
      stats.batchRingValidationAttempts += 1
      for ps in [mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)] {_=try ringDomain(r,ps)}
      let interior=Set(faces.flatMap{c.mapping.triangles[$0]}).subtracting(r).sorted()
      guard interior.allSatisfy({$0>=n}) else {throw Failure.physicalInterior}
      guard prepared.reduce(0,{$0+$1.2.count})+interior.count<=policy.maximumInsertions else {throw Failure.insertBudget}
      prepared.append((faces,r,interior))
     } catch {try permitGrowth(error);failed.append(faces);failedRings.append(try ring(faces))}
    }
    stats.batchFailedComponentCounts.append(failed.count)
    if failed.isEmpty {break}
    guard growth<policy.maximumGrowth else {throw Failure.growthBudget}
    let failedFaces=failed.reduce(into:Set<Int>()){$0.formUnion($1)}
    var added=try batchWitnessNeighbors(failedRings,failedFaces:failedFaces,mesh,selected,cap,n,&stats)
    if added.isSubset(of:selected) {
     var neighbors=failedFaces.reduce(into:Set<Int>()){$0.formUnion(topology.adjacent[$1])}.subtracting(selected)
     neighbors=Set(neighbors.filter{!(Self.edges(c.mapping.triangles[$0]).map{$0.undirected}.contains(cap) && !Set(topology.byEdge[cap] ?? []).intersection(selected).isEmpty)})
     guard let next=neighbors.min() else {throw Failure.noGrowth};added=[next]
    };selected.formUnion(added)
    // Snapshot components may merge. Original region/ring/cap guards are run
    // again at the start of the next global round before any construction.
   }
#else
   for growth in 0...policy.maximumGrowth {
    stats.growthRounds=growth;guard selected.count<=policy.maximumFaces else {throw Failure.faceBudget}
    guard Set(topology.byEdge[cap] ?? []).intersection(selected).count<=1 else {throw Failure.semanticCap}
    let rs=regions(selected);guard rs.count<=policy.maximumCavities else {throw Failure.cavityBudget};stats.selectedFaceCounts.append(selected.count);prepared=[];var failed:Set<Int>?
    for faces in rs {
     do {
      let r=try ring(faces);guard r.count<=policy.maximumRing else {throw Failure.ringBudget}
      for ps in [mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)] {_=try ringDomain(r,ps)}
      let interior=Set(faces.flatMap{c.mapping.triangles[$0]}).subtracting(r).sorted()
      guard interior.allSatisfy({$0>=n}) else {throw Failure.physicalInterior}
      guard prepared.reduce(0,{$0+$1.2.count})+interior.count<=policy.maximumInsertions else {throw Failure.insertBudget}
      prepared.append((faces,r,interior))
     } catch {try permitGrowth(error);failed=faces;break}
    }
    guard let faces=failed else {break}
    guard growth<policy.maximumGrowth else {throw Failure.growthBudget}
    var added=try witnessNeighbors(ring(faces),mesh,selected,cap,n,&stats)
    if added.isEmpty {
     let vertices=Set(faces.flatMap{c.mapping.triangles[$0]}).filter{$0>=n}
     added=vertices.reduce(into:Set<Int>()){$0.formUnion(topology.byVertex[$1])}
    }
    if added.isSubset(of:selected) {
     var neighbors=faces.reduce(into:Set<Int>()){$0.formUnion(topology.adjacent[$1])}.subtracting(selected)
     neighbors=Set(neighbors.filter{!(Self.edges(c.mapping.triangles[$0]).map{$0.undirected}.contains(cap) && !Set(topology.byEdge[cap] ?? []).intersection(selected).isEmpty)})
     guard let next=neighbors.min() else {throw Failure.noGrowth};added=[next]
    };selected.formUnion(added)
   }
#endif
  }
  // One scalar aggregate admission, then one reserved bookkeeping budget.
  let descriptors=prepared.map{ChartComputationalCapacity.PatchCounts(ring:$0.1.count,omitted:$0.2.count,selectedFaces:$0.0.count)}
  let demand:ChartComputationalCapacity.AggregateDemand
  do {
   var aggregateUsed=stats.dpCandidates+stats.selectorWork
   defer {stats.selectorWork=aggregateUsed-stats.dpCandidates}
   demand=try capacity.admitAggregate(descriptors,sharedUsed:&aggregateUsed)
  }
  patchReservation=demand.ownershipWork;patchBookkeeping=PatchBookkeeping(limit:patchReservation)
  try patchBookkeeping.take(64+32*prepared.count+4*N+4*F)
  guard prepared.count<=policy.maximumCavities,demand.patchCount==prepared.count else {throw Failure.cavityBudget}
  var faceOwner=Array(repeating:-1,count:F),omittedOwner=Array(repeating:-1,count:N)
  var ringOwners=Array(repeating:UInt32(0),count:N)
  for (j,item) in prepared.enumerated() {
   try patchBookkeeping.take(16)
   for f in item.0 {try patchBookkeeping.take(8);guard f>=0,f<F,faceOwner[f] == -1 else{throw Failure.input};faceOwner[f]=j}
   let mask=UInt32(1)<<UInt32(j)
   for v in item.1 {try patchBookkeeping.take(8);guard v>=0,v<N,ringOwners[v]&mask==0 else{throw Failure.input};ringOwners[v]|=mask}
  }
  for (j,item) in prepared.enumerated() {
   for v in item.2 {
    try patchBookkeeping.take(8);guard v>=n,v<N,omittedOwner[v] == -1,ringOwners[v]==0 else{throw Failure.physicalInterior};omittedOwner[v]=j
    for f in topology.byVertex[v] {try patchBookkeeping.take(8);guard faceOwner[f]==j else{throw Failure.input}}
   }
  }
  var patchFaces=Array(repeating:[Int](),count:prepared.count),selectedFaces=[Int](),omitted=[Int]()
  for f in 0..<F {try patchBookkeeping.take(8);let owner=faceOwner[f];if owner>=0 {patchFaces[owner].append(f);selectedFaces.append(f)}}
  for v in 0..<N {try patchBookkeeping.take(8);if omittedOwner[v]>=0 {omitted.append(v)}}
  try patchBookkeeping.take(16+8*prepared.count+8*selectedFaces.count)
  guard selectedFaces.count==demand.totalSelectedFaces,omitted.count==demand.totalOmitted,Set(selectedFaces)==selected else{throw Failure.input}
  // One paid immutable Float UV snapshot reused by every patch.
  try patchBookkeeping.take(8*N)
  let representedUV=Self.float(mesh.uv)
  var allRingIndices=[Int](),world=[[Int]](),uv=[[Int]](),drafts=[PatchDraft]()
  for (j,item) in prepared.enumerated() {
   activePatch=j
   let r=item.1,interior=item.2
   guard r.count<=policy.maximumRing,interior.count<=policy.maximumInsertions else{throw Failure.ringBudget}
   let ws=try sharedDP(r,[mesh.w,mesh.f],&stats)
   let us=try sharedDP(r,[mesh.uv,representedUV],&stats)
   guard ws.count==r.count-2,us.count==r.count-2 else{throw Failure.faceBudget}
   try patchBookkeeping.take(32+8*r.count+8*interior.count+8*(ws.count+us.count))
   drafts.append(PatchDraft(ordinal:j,worldStart:world.count,uvStart:uv.count,ringStart:allRingIndices.count,selectedFaces:patchFaces[j],omitted:interior,ring:r,worldSource:ws,uvSource:us))
   world.append(contentsOf:ws);uv.append(contentsOf:us);allRingIndices.append(contentsOf:r)
  }
  activePatch=nil
  var debit=4*N+8*F
  for p in drafts {let r=p.ring.count;debit += 16*r+8*p.selectedFaces.count+4*(8*r*r+16*r+8*max(p.worldSource.count,p.uvSource.count))}
  try reserveSelector(debit,&stats)
  for p in drafts {
   let faces=Set(p.selectedFaces),r=p.ring
   guard p.omitted==p.omitted.sorted(),Set(p.omitted).count==p.omitted.count,p.omitted.allSatisfy({$0>=n && $0<N}),Set(p.omitted).isDisjoint(with:r) else{throw Failure.input}
   guard Set(p.selectedFaces.flatMap{c.mapping.triangles[$0]})==Set(r).union(p.omitted),try ring(faces)==r else{throw Failure.input}
   for v in p.omitted {guard topology.byVertex[v].isSubset(of:faces) else{throw Failure.input}}
   _=try diskCertificate(r,p.worldSource,mesh,representations:[mesh.w,mesh.f])
   _=try diskCertificate(r,p.uvSource,mesh,representations:[mesh.uv,representedUV])
  }
  let excluded=Set(omitted),map=(0..<N).filter{!excluded.contains($0)}
  var inverse=Array(repeating:-1,count:N);for (d,l) in map.enumerated(){inverse[l]=d}
  guard Array(map.prefix(n))==Array(0..<n),(0..<n).allSatisfy({Self.same(initial[$0],boundary[$0])}) else{throw Failure.physicalMutation}
  let outside=c.mapping.triangles.enumerated().filter{!selected.contains($0.offset)}
  let originalOutside=outside.map{$0.element},drawSource=outside.map{$0.offset}+world.indices.map{F+$0}
  let logicalTriangles=originalOutside+world
  guard logicalTriangles.allSatisfy({$0.allSatisfy{inverse[$0]>=0}}) else{throw Failure.input}
  let triangles=logicalTriangles.map{$0.map{inverse[$0]}},wd=map.map{initial[$0]},wf=map.map{local[$0]}
  try patchBookkeeping.take(16+8*triangles.count)
  var drawOwners=outside.map{DrawTriangleOwner.atlas(face:$0.offset)}
  for p in drafts {for i in p.worldSource.indices {drawOwners.append(.patch(ordinal:p.ordinal,worldFace:i))}}
  guard drawOwners.count==triangles.count,triangles.count==demand.finalTriangles,world.count==demand.totalSourceFaces,uv.count==world.count,allRingIndices.count==demand.totalRing else{throw Failure.input}
  var currentTopologyProof=originalTopologyProof
  // Same-invocation exact-sign theorem only; patches or any bitwise change miss.
  // Keep all native area, domain, topology, partition and ledger work unchanged.
  let currentFaceSigns = selected.isEmpty && omitted.isEmpty && drafts.isEmpty && originalFaceScan.positiveSigns?.matchingFinalPair(wd,wf,triangles)==true ? originalFaceScan.positiveSigns:nil
  let worldMinimums=[try certify(wd,triangles,uv:false,topologyProof:&currentTopologyProof,faceProof:currentFaceSigns,representation:.world),try certify(wf,triangles,uv:false,topologyProof:&currentTopologyProof,faceProof:currentFaceSigns,representation:.localFloat)]
  let uvMinimums=originalUVMinimums
  nativeCertificatesPassed=true
  try reserveSelector(N,&stats);try reserveSelector(840,&stats)
  let source=try MaterialSource(self.prepared)
  var shared=stats.dpCandidates+stats.selectorWork
  var observedPhases=[ChartMaterialProof.PhaseReport](),observedEncodingBytes=0
  var proofs=[ChartMaterialProof.Proof]()
  do {
   for p in drafts {
    activePatch=p.ordinal
    let proof=try ChartMaterialProof.build(ring:p.ring,worldSource:p.worldSource,uvSource:p.uvSource,source:source,selectedFaces:p.selectedFaces,omitted:p.omitted,sharedUsed:&shared,capacity:capacity)
    proofs.append(proof);observedPhases.append(contentsOf:proof.phases)
   }
   activePatch=nil
   guard shared<=capacity.limit else{throw Failure.dpBudget}
   let bindingDebit=12*N+4*triangles.count+8*allRingIndices.count+512
   guard shared<=capacity.limit-bindingDebit else{throw Failure.dpBudget};shared += bindingDebit
   let headerBytes=demand.headerBytes,headerSHA=(headerBytes+7)/8
   guard headerBytes<=ChartComputationalCapacity.maximumBytes,shared<=capacity.limit-headerSHA else{throw Failure.dpBudget}
   shared += headerSHA;hashEscrow=headerSHA
   // All new metadata/string work is charged before native header writes.
   try patchBookkeeping.take(16*demand.metadataWords+4*(Self.constructionVersion.utf8.count+identity.utf8.count+132))
   var e=SelectedHoleMappedMeshV5.Encoding();e.string(Self.constructionVersion);e.string(self.prepared.preparationReceipt.resourceSHA256);e.string(self.prepared.referenceIdentity);e.string(identity)
   e.points(boundary);e.points([origin]);e.points(initial);e.points(local);e.points(c.mapping.uv)
   e.ints(map);e.ints(inverse.map{$0+1});e.ints(drawSource);e.ints(selectedFaces);e.ints(omitted);e.ints(allRingIndices)
   for ts in [triangles,world,uv] {e.u(UInt64(ts.count));for t in ts{e.ints(t)}}
   e.u(UInt64(drafts.count))
   for p in drafts {
    for value in [p.ordinal,p.worldStart,p.worldSource.count,p.uvStart,p.uvSource.count,p.ringStart,p.ring.count] {e.u(UInt64(value))}
    e.ints(p.selectedFaces);e.ints(p.omitted)
   }
   guard e.data.count==headerBytes else{throw Failure.input}
   for (j,proof) in proofs.enumerated() {
    activePatch=j
    do {try proof.appendEncoding(to:&e,sharedUsed:&shared,capacity:capacity,hashEscrow:&hashEscrow)} catch {observedEncodingBytes=e.data.count;throw error}
   }
   activePatch=nil;observedEncodingBytes=e.data.count
   guard e.data.count<=8*1024*1024,hashEscrow==(e.data.count+7)/8,shared<=capacity.limit else{throw Failure.dpBudget}
   try patchBookkeeping.take(32+32*drafts.count+8*allRingIndices.count+32*(world.count+uv.count)+8*(selectedFaces.count+omitted.count))
   var patches=[Patch]()
   for p in drafts {
    let proof=proofs[p.ordinal]
    guard proof.source === source,proof.ring==p.ring,proof.worldSource==p.worldSource,proof.uvSource==p.uvSource,proof.selectedFaces==p.selectedFaces,proof.omitted==p.omitted else{throw Failure.input}
    patches.append(Patch(ordinal:p.ordinal,worldStart:p.worldStart,uvStart:p.uvStart,ringStart:p.ringStart,selectedFaces:p.selectedFaces,omitted:p.omitted,ring:p.ring,worldSource:p.worldSource,uvSource:p.uvSource,materialProof:proof,validated:true))
   }
   let digest=e.hash;hashExecuted=true
   return Geometry(source:source,boundary:boundary,logicalWorld:initial,logicalUV:c.mapping.uv,logicalLocalFloat:local,origin:origin,drawWorld:wd,drawLocalFloat:wf,maximumPhysicalReconstructionError:physicalError,maximumLogicalReconstructionError:logicalError,triangles:triangles,drawToLogical:map,logicalToDraw:inverse,drawSource:drawSource,originalAtlasTriangles:c.mapping.triangles,selectedFaces:selectedFaces,omitted:omitted,allRingIndices:allRingIndices,worldSource:world,uvSource:uv,patches:patches,drawOwners:drawOwners,stats:stats,work:shared,worldMinimums:worldMinimums,uvMinimums:uvMinimums,capacity:capacity,hashEscrow:hashEscrow,hashExecuted:hashExecuted,patchBookkeepingReserved:patchReservation,patchBookkeepingSpent:patchBookkeeping.spent,reference:self.prepared.referenceIdentity,policy:identity,digest:digest,provenance:e.data,validated:true)
  } catch {
   if let material=error as? ChartMaterialProof.FailureReceipt {observedPhases.append(contentsOf:material.phases)}
   throw FailureReceipt(underlying:error,reason:String(describing:error),nativeDP:stats.dpCandidates,nativeReservation:stats.selectorWork,sharedUsed:shared,encodingBytes:observedEncodingBytes,materialPhases:observedPhases,completedProofs:proofs,activePatch:activePatch,nativeCertificatesPassed:nativeCertificatesPassed,capacityLimit:capacity.limit,capacityBookkeeping:capacity.bookkeepingWork,hashEscrow:hashEscrow,hashExecuted:hashExecuted,patchBookkeepingReserved:patchReservation,patchBookkeepingSpent:patchBookkeeping.spent)
  }
  } catch {
   if let receipt=error as? FailureReceipt {throw receipt}
   throw FailureReceipt(underlying:error,reason:String(describing:error),nativeDP:stats.dpCandidates,nativeReservation:stats.selectorWork,sharedUsed:stats.dpCandidates+stats.selectorWork,encodingBytes:0,materialPhases:[],completedProofs:[],activePatch:activePatch,nativeCertificatesPassed:nativeCertificatesPassed,capacityLimit:capacity.limit,capacityBookkeeping:capacity.bookkeepingWork,hashEscrow:hashEscrow,hashExecuted:hashExecuted,patchBookkeepingReserved:patchReservation,patchBookkeepingSpent:patchBookkeeping.spent)
  }
 }
 func logicalAttributes(_ g:Geometry,boundaryLambda:[Float],displayShapes:[Float],lambdaMax:Float)throws->LogicalAttributes {
  guard g.validated,g.reference==prepared.referenceIdentity,g.policy==identity,boundaryLambda.count==c.frames.standard.count,displayShapes.count==2,lambdaMax.isFinite,lambdaMax>=1,boundaryLambda.allSatisfy({$0.isFinite && $0>=0 && $0<=lambdaMax}),displayShapes.allSatisfy({$0.isFinite && $0>=(-1) && $0<=1}) else {throw Failure.attributes}
  var lambda=boundaryLambda.map{min($0,lambdaMax)}
  let shape=c.renderRegionByVertex.map{displayShapes[$0]},distance=c.mapping.boundaryDistance.map{Float($0)}
  // Original native Float accumulation and clamping order, before any draw projection.
  for row in c.mapping.meanValueWeights {var v:Float=0;for (i,w) in zip(row.indices,row.weights) {v += min(boundaryLambda[i],lambdaMax)*Float(w)};lambda.append(min(max(v,1),lambdaMax))}
  guard lambda.count==g.logicalWorld.count,shape.count==lambda.count,distance.count==lambda.count,lambda.allSatisfy({$0.isFinite && $0>=0 && $0<=lambdaMax}),shape.allSatisfy({$0.isFinite && $0>=(-1) && $0<=1}),distance.allSatisfy({$0.isFinite && $0>=0 && $0<=1}) else {throw Failure.attributes}
  var e=SelectedHoleMappedMeshV5.Encoding();e.string("chart-logical-attributes/2-original-native-MVC-order");e.string(g.digest);e.string(policy.attributeVersion);e.floats(lambda);e.floats(shape);e.floats(distance)
  return LogicalAttributes(lambda:lambda,regionShape:shape,boundaryDistance:distance,digest:e.hash)
 }

}
#endif
