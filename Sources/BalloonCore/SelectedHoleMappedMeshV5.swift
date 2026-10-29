#if (BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
#if BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
import CryptoKit

/// Detached /6 geometry policy. V5 type name is compatibility-only. NOT_VISUALLY_ACCEPTED. No owner or renderer authority.
struct SelectedHoleMappedMeshV5 {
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
  var successorFailureTriangle=[Int](),successorFailureRepresentation:Int?=nil
  var successorUsed=false,successorSourceFace:Int?=nil,successorEdge=[Int](),successorOldQuality="",successorNewQuality=""
  var overlayPairTests=0, overlayCells=0, newVertices=0, removedFaces=0
  var changedOriginalVertices=[Int](), maximumOriginalDisplacement=0.0
 }
 struct Geometry {
  let boundary:[Vector2], world:[Vector2], worldFloat:[Vector2], uv:[Vector2], uvFloat:[Vector2], triangles:[[Int]]
  let samples:[Sample], stats:Stats, source:String, reference:String, policy:String, digest:String, minimums:[Double]
  let lineage:SelectedHoleGeometricLineage
  fileprivate let validated:Bool
 }
 struct Attributes { let lambda:[Float], regionShape:[Float], boundaryDistance:[Float], sourceRows:[Sample], digest:String }
 // Diagnostic-only latest immutable candidate. It confers no owner/App acceptance.
 // A single value is retained across later calls so an accepted-frame observer can
 // bind the geometry digest, or explicitly classify it as superseded/unpublished.
 struct GenericSuccessorDiagnostic {
  let sequence:UInt64
  let geometry:Geometry?
  let encodedLineage:Data?
  let encodedLineageSHA256:String?
  let captureFailure:String?
 }
 static private(set) var genericSuccessorSequence:UInt64=0
 static private(set) var genericSuccessorDiagnostic:GenericSuccessorDiagnostic?=nil
 static private(set) var genericSuccessorDiagnosticOverflow=false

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
 init(_ p:PreparedApprovedHoleGeometry)throws {
  prepared=p;let c=p.content,loops=c.loops.map{Array($0.start..<($0.start+$0.count))}
  guard loops.count==2 else {throw Failure.input}
  physical=try OrientedBoundaryDomain(outer:loops[0],holes:[loops[1]])
  body=try OrientedBoundaryDomain(outer:Array(2..<(loops[0].count-2)),holes:[loops[1]])
  nozzle=try OrientedBoundaryDomain(outer:c.nozzleMembers)
  boundaryEdges=Set(loops.flatMap{ids in ids.indices.map{HoleGeometryKernel.Edge(a:ids[$0],b:ids[($0+1)%ids.count])}})
  topology=Self.setup(c.mapping.triangles,c.mapping.uv.count)
  _=try certify(c.mapping.uv,c.mapping.triangles,uv:true)
  _=try certify(Self.float(c.mapping.uv),c.mapping.triangles,uv:true)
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
 private func certify(_ p:[Vector2],_ triangles:[[Int]],uv:Bool)throws->Double {
  guard p.count>=c.frames.standard.count,p.count<=c.mapping.uv.count+policy.maximumNewVertices,p.allSatisfy(HoleGeometryKernel.finite),triangles.count<=c.mapping.triangles.count+policy.maximumReplacementTriangles else {throw Failure.input}
  _=try HoleGeometryKernel.validateTopology(triangles,boundary:boundaryEdges,boundaryCount:c.frames.standard.count,totalCount:p.count)
  try physical.validate(in:p,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)
  if !uv {for d in [body,nozzle] {try d.validate(in:p,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)}}
  var minimum=Double.infinity,sum=0.0
  for t in triangles {let a=Self.det(p[t[0]],p[t[1]],p[t[2]]);guard a.isFinite,a>PreparedApprovedHoleGeometry.areaTolerance,try HoleV2Dyadic.sign(p[t[0]],p[t[1]],p[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)>0 else {throw Failure.geometry};minimum=min(minimum,a);sum += a*0.5}
  let area=try physical.signedMeasure(in:p).area
  guard abs(sum-area)<=PreparedApprovedHoleGeometry.partitionTolerance else {throw Failure.geometry};return minimum
 }
 private func badFaces(_ mesh:Mesh)throws->[Int] {
  var out=[Int]()
  for (i,t) in c.mapping.triangles.enumerated() {
   var bad=false
   for ps in [mesh.w,mesh.f] {if Self.det(ps[t[0]],ps[t[1]],ps[t[2]])<=PreparedApprovedHoleGeometry.areaTolerance {bad=true;break};if try HoleV2Dyadic.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)<=0 {bad=true;break}}
   if bad {out.append(i)}
  };return out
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
 // every diagnostic success, bound refusal, and serialization failure unchanged.
 enum NoSharedDiagnosticStage:String {case initialCommonFour="initial_common_four",coarseWorldTwo="coarse_world_two",coarseUVTwo="coarse_uv_two"}
 static var noSharedDiagnosticEnabled=false
 static let noSharedDiagnosticMaximumRecords=32768*17 // birth trace cap * (16 caught cavities + one escaping call)
 static let noSharedDiagnosticMaximumRecordBytes=4*1024*1024
 static let noSharedDiagnosticMaximumBytes=32*1024*1024
 static private(set) var noSharedDiagnosticRecords=[Data]()
 static private(set) var noSharedDiagnosticEventsSeen=0
 static private(set) var noSharedDiagnosticDroppedEvents=0
 static private(set) var noSharedDiagnosticCaptureErrors=0
 static private(set) var noSharedDiagnosticBytes=0
 static private(set) var noSharedDiagnosticOverflow=false
 static private(set) var noSharedDiagnosticLastCaptureError:String?=nil
 private func observedSharedDP(_ r:[Int],_ arrays:[[Vector2]],_ stats:inout Stats,stage:NoSharedDiagnosticStage,mesh:Mesh,target:[Vector2],initial:Mesh,successfulWorldSource:[[Int]]?=nil)throws->[[Int]] {
  do {return try sharedDP(r,arrays,&stats)} catch {
   if Self.noSharedDiagnosticEnabled,error as? Failure == .noSharedTriangulation {
    captureNoShared(r,stats,stage:stage,mesh:mesh,target:target,initial:initial,successfulWorldSource:successfulWorldSource)
   }
   throw error
  }
 }
 private func captureNoShared(_ r:[Int],_ stats:Stats,stage:NoSharedDiagnosticStage,mesh:Mesh,target:[Vector2],initial:Mesh,successfulWorldSource:[[Int]]?) {
  guard Self.noSharedDiagnosticEventsSeen<Self.noSharedDiagnosticMaximumRecords else {
   Self.noSharedDiagnosticOverflow=true
   if Self.noSharedDiagnosticDroppedEvents<Int.max {Self.noSharedDiagnosticDroppedEvents += 1}
   return
  }
  Self.noSharedDiagnosticEventsSeen += 1
  guard Self.noSharedDiagnosticBytes<Self.noSharedDiagnosticMaximumBytes else {
   Self.noSharedDiagnosticOverflow=true;Self.noSharedDiagnosticDroppedEvents += 1;return
  }
  do {
   guard r.count<=policy.maximumRing,target.count<=4096,initial.w.count<=4096,initial.f.count<=4096,
    mesh.w.count<=4096,mesh.f.count==mesh.w.count,mesh.uv.count==mesh.w.count,mesh.versions.count==mesh.w.count,
    mesh.actions.count<=512,mesh.retirements.count<=128,c.mapping.triangles.count<=8192 else {throw Failure.input}
   var retirementTriangles=0
   for row in mesh.retirements {
    let count=row.beforeTriangles.count+row.afterTriangles.count
    guard count<=16384-retirementTriangles,row.star.count<=8192,row.ring.count<=96 else {throw Failure.input}
    retirementTriangles += count
   }
   func words(_ ps:[Vector2])->[String] {ps.flatMap{[String($0.x.bitPattern,radix:16),String($0.y.bitPattern,radix:16)]}}
   func exact(_ qs:[Q])->[[String:Any]] {qs.map {q in let v=q.canonicalWords;return ["sign":v.sign,"numeratorWords":v.numeratorWords,"denominatorWords":v.denominatorWords]}}
   var actions=[[String:Any]]()
   for (index,a) in mesh.actions.enumerated() {
    var row=[String:Any]();row["actionIndex"]=index;row["targetVertex"]=a.targetVertex;row["targetVersion"]=a.targetVersion;row["kind"]=a.kind.rawValue
    row["parents"]=a.parents;row["parentVersions"]=a.parentVersions;row["weightsExactWords"]=exact(a.weights)
    row["weightsDoubleBits"]=a.weightsDouble.map{String($0.bitPattern,radix:16)};row["floatParents"]=a.floatParents;row["floatParentVersions"]=a.floatParentVersions;row["floatWeightsExactWords"]=exact(a.floatWeights)
    row["worldDoubleBits"]=words([a.worldDouble]);row["worldFloatBits"]=words([a.worldFloat]);actions.append(row)
   }
   var retirements=[[String:Any]]()
   for r in mesh.retirements {retirements.append(["actionIndex":r.actionIndex,"vertex":r.vertex,"steiner":r.steiner,"beforeTriangles":r.beforeTriangles,"afterTriangles":r.afterTriangles,"star":r.star,"ring":r.ring,"minimumBits":r.minimums.map{String($0.bitPattern,radix:16)}])}
   var record=[String:Any]()
   record["schema"]="native-no-shared-source-DP-input/1";record["complete"]=true;record["eventOrdinal"]=Self.noSharedDiagnosticEventsSeen
   record["reason"]="noSharedTriangulation";record["stage"]=stage.rawValue
   record["disposition"]=stage == .initialCommonFour ? "caught_by_existing_permitOverlay":"escaping_overlay_source_DP"
   record["representations"]=stage == .initialCommonFour ? ["worldDouble","actualWorldFloat","UVDouble","castUVFloat"]:(stage == .coarseWorldTwo ? ["worldDouble","actualWorldFloat"]:["UVDouble","castUVFloat"])
   record["sourceIdentity"]=SelectedHoleRenderBuildIdentity.sourceIdentity;record["policyIdentity"]=policy.identity
   record["referenceIdentity"]=prepared.referenceIdentity;record["resourceSHA256"]=prepared.preparationReceipt.resourceSHA256
   record["successfulCoarseWorldTriangles"]=successfulWorldSource ?? [];record["successfulCoarseWorldAvailable"]=successfulWorldSource != nil
   record["ring"]=r;record["attemptedTargetBits"]=words(target);record["attemptedTargetAvailable"]=true
   record["targetScope"]="exact boundary argument of this realize call; not live or committed owner pose"
   record["physicalCount"]=target.count;record["originalRenderCount"]=initial.w.count;record["initialVersions"]=initial.versions
   record["initialWorldDoubleBits"]=words(initial.w);record["initialWorldActualFloatBits"]=words(initial.f)
   record["originalAtlasUVBits"]=words(c.mapping.uv);record["originalAtlasTriangles"]=c.mapping.triangles
   record["pendingWorldDoubleBits"]=words(mesh.w);record["pendingWorldActualFloatBits"]=words(mesh.f)
   record["pendingUVDoubleBits"]=words(mesh.uv);record["pendingUVCastFloatBits"]=words(Self.float(mesh.uv));record["pendingVersions"]=mesh.versions
   record["pendingActions"]=actions;record["pendingRetirements"]=retirements
   record["originalBadFaces"]=stats.originalBadFaces;record["completedRegionFaces"]=stats.regions.map{$0.faces}
   record["work"]=["dpCandidates":stats.dpCandidates,"diagonalRepresentationChecks":stats.diagonalRepresentationChecks,"selectorWork":stats.selectorWork,"overlayPairTests":stats.overlayPairTests,"overlayCells":stats.overlayCells,"vertexAttempts":stats.overlayVertexAttempts,"retainedNewVertices":stats.newVertices,"emittedOverlayTriangles":stats.emittedOverlayTriangles]
   record["predicateScope"]="unchanged native allowed-diagonal tests, first-valid DP, ordinary determinant and exact dyadic determinant-minus-areaTolerance"
   record["areaToleranceBits"]=String(PreparedApprovedHoleGeometry.areaTolerance.bitPattern,radix:16)
   let bytes=try JSONSerialization.data(withJSONObject:record,options:[.sortedKeys])
   guard bytes.count<=Self.noSharedDiagnosticMaximumRecordBytes,bytes.count<=Self.noSharedDiagnosticMaximumBytes-Self.noSharedDiagnosticBytes else {
    Self.noSharedDiagnosticOverflow=true;Self.noSharedDiagnosticDroppedEvents += 1;return
   }
   Self.noSharedDiagnosticBytes += bytes.count;Self.noSharedDiagnosticRecords.append(bytes)
  } catch {
   Self.noSharedDiagnosticCaptureErrors += 1
   Self.noSharedDiagnosticLastCaptureError=String(String(describing:error).prefix(256))
  }
 }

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
    guard stats.selectorWork<=policy.maximumDP,stats.dpCandidates<policy.maximumDP-stats.selectorWork else {throw Failure.dpBudget};stats.dpCandidates += 1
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
   let a=mesh.uv[t[0]],b=mesh.uv[t[1]],c=mesh.uv[t[2]]
   let signs=[try HoleV2Dyadic.sign(a,b,p),try HoleV2Dyadic.sign(b,c,p),try HoleV2Dyadic.sign(c,a,p)]
   if signs.min()!>=0 {hits.append((i,t,signs))}
   let fa=uf[t[0]],fb=uf[t[1]],fc=uf[t[2]]
   let floatSigns=[try HoleV2Dyadic.sign(fa,fb,pf),try HoleV2Dyadic.sign(fb,fc,pf),try HoleV2Dyadic.sign(fc,fa,pf)]
   if floatSigns.min()!>=0 {floatHits.append((i,t,floatSigns))}
  }
  stats.doubleUVFaceTests += triangles.count;stats.floatUVFaceTests += triangles.count
  guard let first=hits.first,let floatFirst=floatHits.first else {throw Failure.uvPointOutside}
  var retiredAlias:Int?,retiredStar=Set<Int>(),retiredRing=[Int]()
  if hits.count>2 || floatHits.count>2 {
#if BALLOON_SELECTED_HOLE_GENERATED_SLOT_PROJECTION_EXPERIMENT || BALLOON_DONUT_PRODUCT_PREPARATION
   try stats.projectionWork.charge("aliasConstruction",mesh.uv.count*8+triangles.count*16)
   let used=Set(triangles.flatMap{$0});stats.projectionAliasVertexTests += used.count
   let aliases=used.filter{$0 != vertex && Self.same(uf[$0],pf)}
   guard aliases.count==1,let alias=aliases.first,alias>=c.mapping.uv.count,
    vertex>=c.frames.standard.count,vertex<c.mapping.uv.count,!used.contains(vertex) else {throw Failure.uvPointNonunique}
   stats.projectionStarFaceTests += triangles.count
   let star=Set(triangles.indices.filter{triangles[$0].contains(alias)})
   guard star==Set(floatHits.map{$0.0}),Set(hits.map{$0.0}).isSubset(of:star),star.count<=6 else {throw Failure.uvPointNonunique}
   let r=try ring(star,triangles:triangles)
   guard r.count<=6,!r.contains(vertex),Set(star.flatMap{triangles[$0]})==Set(r).union([alias]) else {throw Failure.insertGeometry}
   retiredAlias=alias;retiredStar=star;retiredRing=r
#else
   throw Failure.uvPointNonunique
#endif
  }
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
  let parentVersions=t.map{mesh.versions[$0]},floatParentVersions=ft.map{mesh.versions[$0]}
  mesh.w[vertex]=z;mesh.f[vertex]=fz;mesh.versions[vertex] += 1
  mesh.actions.append(.init(targetVertex:vertex,targetVersion:mesh.versions[vertex],kind:.reinsertOrderedDoubleAndExactAuthoritativeFloat,parents:t,parentVersions:parentVersions,weights:qs,weightsDouble:roundedWeights,floatParents:ft,floatParentVersions:floatParentVersions,floatWeights:fqs,worldDouble:z,worldFloat:fz))
  if let alias=retiredAlias {
   let replacement=triangles.map{$0.map{$0==alias ? vertex:$0}},children=retiredStar.sorted().map{replacement[$0]}
   stats.projectionCertificateFaceTests += 4*children.count
   try stats.projectionWork.charge("retirementCertificate",children.count*256)
   let minimums=try diskCertificate(retiredRing,children,mesh)
   guard stats.insertedVertices.count<policy.maximumInsertions else {throw Failure.insertBudget}
   mesh.retirements.append(.init(actionIndex:mesh.actions.count-1,vertex:vertex,steiner:alias,beforeTriangles:triangles,afterTriangles:replacement,star:retiredStar.sorted(),ring:retiredRing,minimums:minimums))
   stats.insertedVertices.append(vertex);return replacement
  }
  var removed=Set(hits.map{$0.0});let floatRemoved=Set(floatHits.map{$0.0});var new=[[Int]]()
  func localFan()throws->([Int],[[Int]]) {
   guard removed.count<=policy.maximumInsertionFaces else {throw Failure.insertUnionBudget}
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
   removed.formUnion(floatRemoved);let (r,fan)=try localFan();new=fan
   stats.containingTriangleUnions.append(.init(vertex:vertex,doubleTriangles:hits.map{$0.0},floatTriangles:floatHits.map{$0.0},removedTriangles:removed.sorted(),ring:r,replacementTriangles:new.count))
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
  var badEdges=try failedEdges(new),rounds=[ExpansionRound]()
  while !badEdges.isEmpty {
   var added=Set<Int>()
   for edge in badEdges {
    var incident=[Int]()
    for (i,t) in triangles.enumerated() {stats.insertionNeighborFaceTests += 1;if t.contains(edge.a) && t.contains(edge.b) {incident.append(i)}}
    guard incident.count==2 else {throw Failure.insertGeometry}
    added.formUnion(Set(incident).subtracting(removed))
   }
   guard !added.isEmpty else {throw Failure.insertGeometry}
   removed.formUnion(added);let (r,fan)=try localFan();new=fan
   rounds.append(.init(badEdges:badEdges.map{[$0.a,$0.b]},added:added.sorted(),removed:removed.sorted(),ring:r))
   badEdges=try failedEdges(new)
  }
  if !rounds.isEmpty {stats.insertionChildEdgeExpansions.append(.init(vertex:vertex,rounds:rounds))}
  guard stats.insertedVertices.count<policy.maximumInsertions else {throw Failure.insertBudget};stats.insertedVertices.append(vertex)
  return triangles.enumerated().filter{!removed.contains($0.offset)}.map{$0.element}+new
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
 private func intersection(_ polygon:[Point],_ clip:[Point])throws->[Point] {
  var poly=polygon
  for i in clip.indices {let a=clip[i],b=clip[(i+1)%clip.count];var out=[Point]();if poly.isEmpty {return []}
   for j in poly.indices {let u=poly[j],v=poly[(j+1)%poly.count],du=try Self.qdet(a,b,u),dv=try Self.qdet(a,b,v)
    if du.sign>=0 {out.append(u)}
    if du.sign*dv.sign<0 {
     let t=try du.divided(by:du.subtracting(dv))
     let dx=try v.x.subtracting(u.x).multiplied(by:t),dy=try v.y.subtracting(u.y).multiplied(by:t)
     out.append(Point(x:try u.x.adding(dx),y:try u.y.adding(dy)))
    }
   }
   var clean=[Point]();for p in out {if clean.last != p {clean.append(p)}};if clean.count>1,clean.first==clean.last {clean.removeLast()};poly=clean
   // Intersection of two triangles has at most six distinct corners; retain collinear subdivision points.
   guard poly.count<=12 else {throw Failure.canonicalCell}
  };return poly
 }
 private func cellTriangles(_ poly:[Point])throws->[[Int]] {
  let k=poly.count;guard k>=3,k<=12 else {throw Failure.canonicalCell};var dp=[Edge:[[Int]]]()
  for i in 0..<(k-1) {dp[Edge(a:i,b:i+1)]=[]}
  for length in 2..<k {for i in 0..<(k-length) {let j=i+length
   for m in (i+1)..<j {if let left=dp[Edge(a:i,b:m)],let right=dp[Edge(a:m,b:j)],try Self.qdet(poly[i],poly[m],poly[j]).sign>0 {dp[Edge(a:i,b:j)]=left+right+[[i,m,j]];break}}
  }}
  guard let out=dp[Edge(a:0,b:k-1)] else {throw Failure.canonicalCell};return out
 }
 private func mapPoint(_ p:Point,_ canonical:[Int:Point],_ triangles:[[Int]],_ array:[Vector2],record:(([Int],[Q])->Void)?=nil)throws->Vector2 {
  var hits=[Point]()
  for t in triangles {let a=canonical[t[0]]!,b=canonical[t[1]]!,c=canonical[t[2]]!,den=try Self.qdet(a,b,c)
   let weights=[try Self.qdet(p,b,c).divided(by:den),try Self.qdet(a,p,c).divided(by:den),try Self.qdet(a,b,p).divided(by:den)]
   if weights.allSatisfy({$0.sign>=0}) {
    var x=Q(0),y=Q(0)
    for (i,weight) in zip(t,weights) {let px=try Q(exactly:array[i].x).multiplied(by:weight),py=try Q(exactly:array[i].y).multiplied(by:weight);x=try x.adding(px);y=try y.adding(py)}
    if hits.isEmpty {record?(t,weights)}
    hits.append(Point(x:x,y:y))
   }
  }
  guard let p=hits.first,hits.allSatisfy({$0==p}) else {throw Failure.canonicalMapNonunique}
  return Vector2(x:try p.x.toDouble(),y:try p.y.toDouble())
 }
 private func overlay(_ r:[Int],_ mesh:inout Mesh,_ stats:inout Stats,diagnosticTarget:[Vector2],diagnosticInitial:Mesh,sources:([[Int]],[[Int]])?=nil)throws->([[Int]],[[Int]],[[Int]],[Int]) {
  let canonical=Dictionary(uniqueKeysWithValues:r.enumerated().map{($0.element,Point(x:Q($0.offset),y:Q($0.offset*$0.offset)))})
  let worldTriangles:[[Int]],uvTriangles:[[Int]]
  if let sources=sources {worldTriangles=sources.0;uvTriangles=sources.1} else {worldTriangles=try observedSharedDP(r,[mesh.w,mesh.f],&stats,stage:.coarseWorldTwo,mesh:mesh,target:diagnosticTarget,initial:diagnosticInitial);uvTriangles=try observedSharedDP(r,[mesh.uv,Self.float(mesh.uv)],&stats,stage:.coarseUVTwo,mesh:mesh,target:diagnosticTarget,initial:diagnosticInitial,successfulWorldSource:worldTriangles)}
  var index=Dictionary(uniqueKeysWithValues:canonical.map{($0.value,$0.key)}),triangles=[[Int]](),sourceFaces=[Int]()
  for (sourceFace,ta) in worldTriangles.enumerated() {for tb in uvTriangles {
   stats.overlayPairTests += 1;guard stats.overlayPairTests<=policy.maximumPairs else {throw Failure.overlayPairBudget}
   var poly=try intersection(ta.map{canonical[$0]!},tb.map{canonical[$0]!})
   if poly.count<3 {continue};var area=Q(0)
   for i in poly.indices {area=try area.adding(Self.qdet(poly[0],poly[i],poly[(i+1)%poly.count]))}
   if area.isZero {continue}
   stats.overlayCells += 1;guard stats.overlayCells<=policy.maximumCells else {throw Failure.overlayCellBudget}
   var start=0;for i in 1..<poly.count {if try Self.pointLess(poly[i],poly[start]) {start=i}}
   poly=Array(poly[start...])+Array(poly[..<start]);var ids=[Int]()
   for p in poly {
    if index[p]==nil {
     guard stats.overlayVertexAttempts<policy.maximumNewVertices else {throw Failure.overlayVertexBudget};stats.overlayVertexAttempts += 1
     let v=mesh.w.count;index[p]=v;stats.newVertices += 1
     var parents=[Int](),floatParents=[Int](),weights=[Q](),floatWeights=[Q]()
     let wd=try mapPoint(p,canonical,worldTriangles,mesh.w,record:{parents=$0;weights=$1}),wf=try mapPoint(p,canonical,worldTriangles,mesh.f,record:{floatParents=$0;floatWeights=$1}),u=try mapPoint(p,canonical,uvTriangles,mesh.uv)
     guard parents.count==3,weights.count==3 else {throw SelectedHoleGeometricLineage.Failure.missingParents}
     guard parents==floatParents,weights==floatWeights else {throw SelectedHoleGeometricLineage.Failure.inconsistentParents}
     let target=mesh.w.count,parentVersions=parents.map{mesh.versions[$0]},floatParentVersions=floatParents.map{mesh.versions[$0]}
     mesh.w.append(wd);mesh.f.append(Self.float([wf])[0]);mesh.uv.append(u);mesh.versions.append(0)
     mesh.actions.append(.init(targetVertex:target,targetVersion:0,kind:.overlayExactDoubleAndActualFloat,parents:parents,parentVersions:parentVersions,weights:weights,weightsDouble:try weights.map{try $0.toDouble()},floatParents:floatParents,floatParentVersions:floatParentVersions,floatWeights:floatWeights,worldDouble:wd,worldFloat:mesh.f[target]))
    };ids.append(index[p]!)
   }
   let childCount=poly.count-2
   guard stats.emittedOverlayTriangles<=policy.maximumReplacementTriangles,childCount<=policy.maximumReplacementTriangles-stats.emittedOverlayTriangles else {throw Failure.overlayTriangleBudget}
   stats.emittedOverlayTriangles += childCount
   let children=try cellTriangles(poly).map{$0.map{ids[$0]}}
   guard children.count==childCount else {throw Failure.canonicalCell}
   triangles += children;sourceFaces += Array(repeating:sourceFace,count:children.count)
   guard triangles.count<=policy.maximumReplacementTriangles else {throw Failure.overlayTriangleBudget}
  }};return (triangles,worldTriangles,uvTriangles,sourceFaces)
 }
 // One conservative shared-work reservation, never refunded. Units are documented
 // source assessments, not a wall-clock cost equivalence to native DP candidates.
 private static func retryEligible(_ failure:Failure?,representation:Int?,used:Bool)->Bool {
  guard !used,failure == .overlayRepresentation,let representation=representation else {return false}
  return representation>=0 && representation<2
 }
 private func reserveSelector(_ amount:Int,_ stats:inout Stats)throws {
  guard amount>=0,stats.selectorWork<=policy.maximumDP,stats.dpCandidates<=policy.maximumDP-stats.selectorWork,
   amount<=policy.maximumDP-stats.selectorWork-stats.dpCandidates else {throw Failure.dpBudget}
  stats.selectorWork += amount
 }
 private func sourceQuality(_ triangles:[[Int]],_ arrays:[[Vector2]])throws->Q {
  var minimum:Q?=nil
  for ps in arrays {for t in triangles {
   let p=try t.map{try Self.qpoint(ps[$0])},area=try Self.qdet(p[0],p[1],p[2])
   var longest=Q(0)
   for k in 0..<3 {let a=p[k],b=p[(k+1)%3],dx=try b.x.subtracting(a.x),dy=try b.y.subtracting(a.y)
    let squared=try dx.multiplied(by:dx).adding(dy.multiplied(by:dy))
    if try squared.compared(to:longest)>0 {longest=squared}
   }
   let score=try area.divided(by:longest)
   if let old=minimum {if try score.compared(to:old)<0 {minimum=score}} else {minimum=score}
  }}
  guard let result=minimum else {throw Failure.geometry};return result
 }
 private func sourceGeometryIneligible(_ error:Error)->Bool {
  if let error=error as? Failure {return [.overlayRepresentation,.overlayPartition,.diskIncidence,.diskBoundaryEuler,.nonDisk,.nonmanifold].contains(error)}
  if let error=error as? OrientedBoundaryDomain.Failure {
   switch error {case .wrongWinding,.zeroEdge,.crossingOrTouching,.holeOutsideOuter,.nonpositiveArea:return true;default:return false}
  }
  return false
 }
 private func chooseSourceSuccessor(_ r:[Int],_ world:[[Int]],_ failedSource:Int,_ mesh:Mesh,_ stats:inout Stats)throws->[[Int]]? {
  guard !stats.successorUsed,r.count>=3,r.count<=policy.maximumRing,world.count==r.count-2,world.indices.contains(failedSource) else {return nil}
  // All factors are bounded before integer arithmetic: ring<=96, faces<=94.
  let reservation=12*world.count+3*(1+6+4*(8*16+16*4+8*2)+8*64+16)+2*(8*r.count*r.count+16*r.count+8*world.count)+3
  try reserveSelector(reservation,&stats)
  var byEdge=[Edge:[Int]]()
  for (i,t) in world.enumerated() {for e in Self.edges(t) {byEdge[e.undirected,default:[]].append(i)}}
  let boundary=Set(Self.edges(r).map{$0.undirected}),cap=Edge(a:c.bodyFluidCap.a,b:c.bodyFluidCap.b).undirected
  let sourceEdges:[Edge]=Self.edges(world[failedSource])
  let undirectedEdges:[Edge]=sourceEdges.map { edge in edge.undirected }
  let edges:[Edge]=undirectedEdges.sorted { (left:Edge,right:Edge) -> Bool in
   if left.a==right.a {return left.b<right.b};return left.a<right.a
  }
  var best:([[Int]],Q,Edge,Q)?=nil
  for edge in edges {
   guard !boundary.contains(edge),edge != cap,let incident=byEdge[edge],incident.count==2 else {continue}
   let pair=Set(incident),quad:[Int]
   do {quad=try ring(pair,triangles:world)} catch {if sourceGeometryIneligible(error) {continue};throw error}
   guard quad.count==4,Set(quad).count==4 else {continue}
   let old=incident.sorted().map{world[$0]},new:[[Int]],diagonal:Edge
   if edge==Edge(a:quad[0],b:quad[2]).undirected {
    new=[[quad[0],quad[1],quad[3]],[quad[1],quad[2],quad[3]]];diagonal=Edge(a:quad[1],b:quad[3]).undirected
   } else if edge==Edge(a:quad[1],b:quad[3]).undirected {
    new=[[quad[0],quad[1],quad[2]],[quad[0],quad[2],quad[3]]];diagonal=Edge(a:quad[0],b:quad[2]).undirected
   } else {continue}
   do {
    _=try diskCertificate(quad,old,mesh,representations:[mesh.w,mesh.f])
    _=try diskCertificate(quad,new,mesh,representations:[mesh.w,mesh.f])
   } catch {if sourceGeometryIneligible(error) {continue};throw error}
   let oldScore=try sourceQuality(old,[mesh.w,mesh.f]),score=try sourceQuality(new,[mesh.w,mesh.f])
   guard try score.compared(to:oldScore)>0 else {continue}
   let candidate=world.enumerated().filter{!pair.contains($0.offset)}.map{$0.element}+new
   if let previous=best {
    let comparison=try score.compared(to:previous.1)
    if comparison<0 || (comparison==0 && (diagonal.a>previous.2.a || (diagonal.a==previous.2.a && diagonal.b>=previous.2.b))) {continue}
   }
   best=(candidate,score,diagonal,oldScore)
  }
  guard let chosen=best else {return nil}
  _=try diskCertificate(r,chosen.0,mesh,representations:[mesh.w,mesh.f])
  stats.successorSourceFace=failedSource;stats.successorEdge=[chosen.2.a,chosen.2.b]
  stats.successorOldQuality=String(describing:chosen.3.canonicalWords);stats.successorNewQuality=String(describing:chosen.1.canonicalWords)
  return chosen.0
 }

 private func permitGrowth(_ error:Error)throws {
  guard let e=error as? OrientedBoundaryDomain.Failure else {throw error}
  switch e {case .wrongWinding,.zeroEdge,.crossingOrTouching,.holeOutsideOuter,.nonpositiveArea:return;default:throw error}
 }
 private func permitOverlay(_ error:Error)throws {
  guard let e=error as? Failure else {throw error}
  switch e {case .noSharedTriangulation,.insertGeometry,.uvPointOutside,.uvPointNonunique,.duplicateUV,.uvOverlap:return;default:throw error}
 }
 // Ring witnesses derive outside original faces from topology, never shape/index literals.
 // Existing ring/growth caps bound pair tests to 8 * 4 * 96 * 93 / 2 = 142848.
 // Original incidence bounds star work; the next iteration retains face/cap/disk checks.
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
 func realize(_ boundary:[Vector2])throws->Geometry {try realize(boundary,beforePhase:{_ in})}
 private func realize(_ boundary:[Vector2],beforePhase:(Phase)throws->Void)throws->Geometry {
  guard boundary.count==c.frames.standard.count,boundary.allSatisfy(HoleGeometryKernel.finite) else {throw Failure.input}
  for ps in [boundary,Self.float(boundary)] {for domain in [physical,body,nozzle] {try domain.validate(in:ps,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)}}
  var mesh=Mesh(w:HoleGeometryKernel.map(boundary,mapping:c.mapping,float:false),f:HoleGeometryKernel.map(boundary,mapping:c.mapping,float:true),uv:c.mapping.uv),stats=Stats()
  let original=mesh,originalCount=mesh.w.count,n=boundary.count,cap=Edge(a:c.bodyFluidCap.a,b:c.bodyFluidCap.b).undirected
  stats.originalBadFaces=try badFaces(mesh)
  var selected=Set(stats.originalBadFaces),replacement=[[Int]]()
  if !selected.isEmpty {
   for i in selected.sorted() {for v in c.mapping.triangles[i] where v>=n {selected.formUnion(topology.byVertex[v])}}
   var prepared=[(Set<Int>,[Int],[Int])]()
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
      try beforePhase(.ringValidation)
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
    try beforePhase(.witnessExpansion)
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
      try beforePhase(.ringValidation)
      for ps in [mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)] {_=try ringDomain(r,ps)}
      let interior=Set(faces.flatMap{c.mapping.triangles[$0]}).subtracting(r).sorted()
      guard interior.allSatisfy({$0>=n}) else {throw Failure.physicalInterior}
      guard prepared.reduce(0,{$0+$1.2.count})+interior.count<=policy.maximumInsertions else {throw Failure.insertBudget}
      prepared.append((faces,r,interior))
     } catch {try permitGrowth(error);failed=faces;break}
    }
    guard let faces=failed else {break}
    guard growth<policy.maximumGrowth else {throw Failure.growthBudget}
    try beforePhase(.witnessExpansion)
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
   for (faces,r,interior) in prepared {
    var trialStats=stats,trial=mesh,triangles=[[Int]](),minimums=[Double](),fallback:String?,worldTriangles=[[Int]](),uvTriangles=[[Int]]()
    do {
     try beforePhase(.sharedDP);triangles=try observedSharedDP(r,[trial.w,trial.f,trial.uv,Self.float(trial.uv)],&trialStats,stage:.initialCommonFour,mesh:trial,target:boundary,initial:original);minimums=try diskCertificate(r,triangles,trial)
     for v in interior {try beforePhase(.sharedInsertion);triangles=try insert(v,&trial,triangles,&trialStats)}
     _=try diskCertificate(r,triangles,trial)
    } catch {try permitOverlay(error);fallback=String(describing:error)}
    stats.dpCandidates=trialStats.dpCandidates;stats.diagonalRepresentationChecks=trialStats.diagonalRepresentationChecks
    stats.doubleUVFaceTests=trialStats.doubleUVFaceTests;stats.floatUVFaceTests=trialStats.floatUVFaceTests;stats.insertionNeighborFaceTests=trialStats.insertionNeighborFaceTests
    stats.projectionAliasVertexTests=trialStats.projectionAliasVertexTests;stats.projectionStarFaceTests=trialStats.projectionStarFaceTests;stats.projectionCertificateFaceTests=trialStats.projectionCertificateFaceTests;stats.projectionWork=trialStats.projectionWork
    let method:String
    if fallback==nil {
     mesh=trial;stats.insertedVertices=trialStats.insertedVertices
     stats.containingTriangleUnions=trialStats.containingTriangleUnions;stats.insertionChildEdgeExpansions=trialStats.insertionChildEdgeExpansions;method="shared-DP"
    }
    else {
     try beforePhase(.overlay)
     let beforeOverlay=mesh,retainedNewVertices=stats.newVertices
     let result=try overlay(r,&mesh,&stats,diagnosticTarget:boundary,diagnosticInitial:original);triangles=result.0;worldTriangles=result.1;uvTriangles=result.2
     var failedRepresentation:Int?=nil,failedTriangle:Int?=nil
     do {minimums=try diskCertificate(r,triangles,mesh,onDeterminantFailure:{failedRepresentation=$0;failedTriangle=$1})}
     catch {
      guard Self.retryEligible(error as? Failure,representation:failedRepresentation,used:stats.successorUsed),let ordinal=failedTriangle,result.3.indices.contains(ordinal) else {throw error}
      let sourceFace=result.3[ordinal]
      guard let replacementWorld=try chooseSourceSuccessor(r,worldTriangles,sourceFace,beforeOverlay,&stats) else {throw error}
      stats.successorUsed=true;stats.successorFailureTriangle=triangles[ordinal];stats.successorFailureRepresentation=failedRepresentation
      let pairs=replacementWorld.count*uvTriangles.count
      guard stats.overlayPairTests<=policy.maximumPairs,pairs<=policy.maximumPairs-stats.overlayPairTests else {throw Failure.overlayPairBudget}
      guard stats.overlayCells<policy.maximumCells else {throw Failure.overlayCellBudget}
      guard stats.overlayVertexAttempts<policy.maximumNewVertices else {throw Failure.overlayVertexBudget}
      guard stats.emittedOverlayTriangles<policy.maximumReplacementTriangles else {throw Failure.overlayTriangleBudget}
      mesh=beforeOverlay;stats.newVertices=retainedNewVertices
      let successor=try overlay(r,&mesh,&stats,diagnosticTarget:boundary,diagnosticInitial:original,sources:(replacementWorld,uvTriangles))
      triangles=successor.0;worldTriangles=successor.1
      minimums=try diskCertificate(r,triangles,mesh)
     }
     method=worldTriangles != result.1 ? "exact-overlay-coarse-world-successor":"exact-overlay"
     for v in interior {try beforePhase(.overlayInsertion);triangles=try insert(v,&mesh,triangles,&stats)}
     _=try diskCertificate(r,triangles,mesh)
    }
    stats.regions.append(Region(faces:faces.sorted(),ring:r,originalInterior:interior,method:method,fallback:fallback,stage1Minimums:minimums,worldTriangles:worldTriangles,uvTriangles:uvTriangles));replacement += triangles
    guard replacement.count<=policy.maximumReplacementTriangles else {throw Failure.overlayTriangleBudget}
   }
  }
  let constructionTriangles=c.mapping.triangles.enumerated().filter{!selected.contains($0.offset)}.map{$0.element}+replacement
  let outputProjection:SelectedHoleGeneratedSlotProjection?
  if mesh.retirements.isEmpty {outputProjection=nil}
  else {
   let used=Set(constructionTriangles.flatMap{$0})
   let projection=SelectedHoleGeneratedSlotProjection(originalCount:originalCount,physicalCount:n,constructionCount:mesh.w.count,outputToConstruction:(0..<mesh.w.count).filter{used.contains($0)},constructionTriangles:constructionTriangles,retirements:mesh.retirements)
   try projection.validateStructure(actionCount:mesh.actions.count,work:&stats.projectionWork);outputProjection=projection
  }
  let outputWorld=try outputProjection?.project(mesh.w,work:&stats.projectionWork) ?? mesh.w,outputFloat=try outputProjection?.project(mesh.f,work:&stats.projectionWork) ?? mesh.f,outputUV=try outputProjection?.project(mesh.uv,work:&stats.projectionWork) ?? mesh.uv
  let triangles=try outputProjection?.outputTriangles(work:&stats.projectionWork) ?? constructionTriangles
  stats.removedFaces=selected.count
  for i in 0..<originalCount {
   stats.maximumOriginalDisplacement=max(stats.maximumOriginalDisplacement,max(abs(mesh.w[i].x-original.w[i].x),abs(mesh.w[i].y-original.w[i].y)))
   if !Self.same(mesh.w[i],original.w[i]) {stats.changedOriginalVertices.append(i)}
  }
  guard (0..<n).allSatisfy({Self.same(mesh.w[$0],boundary[$0]) && Self.same(mesh.f[$0],original.f[$0])}) else {throw Failure.physicalMutation}
  guard triangles.contains(where:{Self.edges($0).map{$0.undirected}.contains(cap)}) else {throw Failure.capRemoved}
  let uf=Self.float(outputUV),minimums=[try certify(outputWorld,triangles,uv:false),try certify(outputFloat,triangles,uv:false),try certify(outputUV,triangles,uv:true),try certify(uf,triangles,uv:true)]
  let samples=try (originalCount..<outputUV.count).map{try sample(outputUV[$0])}
  let source=prepared.preparationReceipt.resourceSHA256,reference=prepared.referenceIdentity
  var encoding=Encoding();encoding.string("hole-v5-geometry-counted-be-bits/1");encoding.string(source);encoding.string(reference);encoding.string(policy.identity)
  for p in [boundary,outputWorld,outputFloat,outputUV,uf] {encoding.points(p)};encoding.u(UInt64(triangles.count));for t in triangles {encoding.ints(t)}
  encoding.u(UInt64(samples.count));for s in samples {encoding.u(UInt64(s.face));encoding.ints(s.vertices);encoding.doubles(s.weights);encoding.points([s.uv])}
  encoding.ints(stats.originalBadFaces);encoding.ints(stats.changedOriginalVertices);encoding.ints(stats.insertedVertices);encoding.u(UInt64(stats.dpCandidates));encoding.u(UInt64(stats.overlayPairTests));encoding.u(UInt64(stats.overlayCells));encoding.u(UInt64(stats.newVertices));encoding.u(UInt64(stats.regions.count))
  for r in stats.regions {encoding.ints(r.faces);encoding.ints(r.ring);encoding.ints(r.originalInterior);encoding.string(r.method);encoding.string(r.fallback ?? "")}
  if outputProjection != nil {
   // Acyclic binding: hash the complete construction history/projection with an empty geometry digest.
   let construction=SelectedHoleGeometricLineage(geometryDigest:"",physicalCount:n,originalRenderCount:originalCount,initialWorld:original.w,initialWorldFloat:original.f,actions:mesh.actions,finalVersions:mesh.versions,finalWorld:mesh.w,finalWorldFloat:mesh.f,uvFloat:Self.float(mesh.uv),triangles:constructionTriangles,outputProjection:outputProjection,constructionUV:mesh.uv)
   var bindingWork=SelectedHoleGeneratedSlotProjection.Work()
   let bindingDigest=try construction.encodedDigest(workReport:{bindingWork=$0})
   try stats.projectionWork.charge("constructionBindingEncoding",bindingWork.used)
   encoding.string("generated-slot-projection-construction/1");encoding.string(bindingDigest)
  }
  encoding.u(UInt64(stats.selectorWork));encoding.u(UInt64(stats.overlayVertexAttempts));encoding.u(UInt64(stats.emittedOverlayTriangles));encoding.u(stats.successorUsed ? 1:0);encoding.ints(stats.successorEdge)
  let digest=encoding.hash
  guard mesh.versions.count==mesh.w.count,mesh.actions.count==stats.newVertices+stats.insertedVertices.count,mesh.actions.count<=policy.maximumNewVertices+policy.maximumInsertions else {throw SelectedHoleGeometricLineage.Failure.inconsistentCounts}
  let lineage=SelectedHoleGeometricLineage(geometryDigest:digest,physicalCount:n,originalRenderCount:originalCount,initialWorld:original.w,initialWorldFloat:original.f,actions:mesh.actions,finalVersions:mesh.versions,finalWorld:mesh.w,finalWorldFloat:mesh.f,uvFloat:Self.float(mesh.uv),triangles:constructionTriangles,outputProjection:outputProjection,constructionUV:mesh.uv)
  let geometry=Geometry(boundary:boundary,world:outputWorld,worldFloat:outputFloat,uv:outputUV,uvFloat:uf,triangles:triangles,samples:samples,stats:stats,source:source,reference:reference,policy:policy.identity,digest:digest,minimums:minimums,lineage:lineage,validated:true)
  if stats.successorUsed {
   if Self.genericSuccessorSequence<UInt64.max {
    Self.genericSuccessorSequence += 1
    do {
     guard geometry.world.count<=4096,geometry.worldFloat.count<=4096,geometry.uv.count<=4096,geometry.uvFloat.count<=4096,
      geometry.boundary.count<=4096,geometry.triangles.count<=8192,geometry.samples.count<=policy.maximumNewVertices,
      geometry.lineage.actions.count<=policy.maximumNewVertices+policy.maximumInsertions,geometry.stats.regions.count<=policy.maximumCavities else {throw Failure.input}
     let bytes=try geometry.lineage.encodedActions()
     guard bytes.count<=2*1024*1024 else {throw Failure.input}
     let hash=SHA256.hash(data:bytes).map{String(format:"%02x",$0)}.joined()
     Self.genericSuccessorDiagnostic=GenericSuccessorDiagnostic(sequence:Self.genericSuccessorSequence,geometry:geometry,encodedLineage:bytes,encodedLineageSHA256:hash,captureFailure:nil)
    } catch {
     Self.genericSuccessorDiagnostic=GenericSuccessorDiagnostic(sequence:Self.genericSuccessorSequence,geometry:nil,encodedLineage:nil,encodedLineageSHA256:nil,captureFailure:String(String(describing:error).prefix(256)))
    }
   } else {
    Self.genericSuccessorDiagnosticOverflow=true;Self.genericSuccessorDiagnostic=nil
   }
  }
  return geometry
 }
 private func sample(_ uv:Vector2)throws->Sample {
  var hits=[Sample]()
  for (i,t) in c.mapping.triangles.enumerated() {let a=c.mapping.uv[t[0]],b=c.mapping.uv[t[1]],d=c.mapping.uv[t[2]]
   if uv.x<min(a.x,b.x,d.x) || uv.x>max(a.x,b.x,d.x) || uv.y<min(a.y,b.y,d.y) || uv.y>max(a.y,b.y,d.y) {continue}
   let signs=[try HoleV2Dyadic.sign(uv,b,d),try HoleV2Dyadic.sign(a,uv,d),try HoleV2Dyadic.sign(a,b,uv)]
   if signs.contains(where:{$0<0}) {continue}
   let den=Self.det(a,b,d),w=[Self.det(uv,b,d)/den,Self.det(a,uv,d)/den,Self.det(a,b,uv)/den]
   guard w.allSatisfy({$0.isFinite && $0>=0 && $0<=1}),abs(w.reduce(0,+)-1)<=1e-12 else {throw Failure.arithmetic}
   let q=a*w[0]+b*w[1]+d*w[2];guard abs(q.x-uv.x)<=1e-12,abs(q.y-uv.y)<=1e-12 else {throw Failure.arithmetic}
   hits.append(.init(face:i,vertices:t,weights:w,uv:uv))
  }
  guard let first=hits.first else {throw Failure.atlas}
  if hits.count>1 {let common=hits.dropFirst().reduce(Set(first.vertices)){$0.intersection($1.vertices)};guard !common.isEmpty else {throw Failure.atlas};for h in hits {for (v,w) in zip(h.vertices,h.weights) where !common.contains(v) {guard w==0 else {throw Failure.arithmetic}}}}
  return first
 }
 struct Encoding {
  var data=Data()
  mutating func u(_ x:UInt64) {var word=x.bigEndian;withUnsafeBytes(of:&word) {data.append(contentsOf:$0)}}
  mutating func string(_ x:String) {let b=Array(x.utf8);u(UInt64(b.count));data.append(contentsOf:b)}
  mutating func points(_ x:[Vector2]) {u(UInt64(x.count));for p in x {u(p.x.bitPattern);u(p.y.bitPattern)}}
  mutating func ints(_ x:[Int]) {u(UInt64(x.count));for i in x {u(UInt64(i))}}
  mutating func floats(_ x:[Float]) {u(UInt64(x.count));for f in x {u(UInt64(f.bitPattern))}}
  mutating func doubles(_ x:[Double]) {u(UInt64(x.count));for d in x {u(d.bitPattern)}}
  var hash:String {SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()}
 }
 func attributes(_ geometry:Geometry,boundaryLambda:[Float],displayShapes:[Float],lambdaMax:Float)throws->Attributes {
  guard geometry.validated,geometry.reference==prepared.referenceIdentity,geometry.policy==policy.identity,boundaryLambda.count==c.frames.standard.count,displayShapes.count==2,lambdaMax.isFinite,lambdaMax>=1,boundaryLambda.allSatisfy({$0.isFinite && $0>=0 && $0<=lambdaMax}),displayShapes.allSatisfy({$0.isFinite && $0>=(-1) && $0<=1}) else {throw Failure.attributes}
  var lambda=boundaryLambda.map{min($0,lambdaMax)},shape=c.renderRegionByVertex.map {displayShapes[$0]},distance=c.mapping.boundaryDistance.map{Float($0)}
  for row in c.mapping.meanValueWeights {var v:Float=0;for (i,w) in zip(row.indices,row.weights) {v += min(boundaryLambda[i],lambdaMax)*Float(w)};lambda.append(min(max(v,1),lambdaMax))}
  for row in geometry.samples {var l:Double=0,s:Double=0,d:Double=0
   for (i,w) in zip(row.vertices,row.weights) {l += Double(lambda[i])*w;s += Double(shape[i])*w;d += Double(distance[i])*w}
   guard l.isFinite,s.isFinite,d.isFinite else {throw Failure.attributes};lambda.append(Float(l));shape.append(Float(s));distance.append(Float(d))
  }
  guard lambda.count==geometry.world.count,shape.count==lambda.count,distance.count==lambda.count,lambda.allSatisfy({$0.isFinite && $0>=0 && $0<=lambdaMax}),shape.allSatisfy({$0.isFinite && $0>=(-1) && $0<=1}),distance.allSatisfy({$0.isFinite && $0>=0 && $0<=1}) else {throw Failure.attributes}
  var encoding=Encoding();encoding.string("hole-v2-attributes-counted-be-bits/1");encoding.string(geometry.digest);encoding.string(policy.attributeVersion);encoding.floats(lambda);encoding.floats(shape);encoding.floats(distance)
  return .init(lambda:lambda,regionShape:shape,boundaryDistance:distance,sourceRows:geometry.samples,digest:encoding.hash)
 }
#if HOLE_V5_LEAF
 func leafRealizeFault(_ boundary:[Vector2],phase:Phase,fault:Error,attempts:inout Int)throws->Geometry {
  try realize(boundary,beforePhase:{p in if p==phase {attempts += 1;throw fault}})
 }
 func leafCertify(_ positions:[Vector2],triangles:[[Int]],uv:Bool)throws->Double {try certify(positions,triangles,uv:uv)}
 func leafCell(_ points:[Vector2])throws->[[Int]] {try cellTriangles(points.map{try Self.qpoint($0)})}
 func leafSample(_ uv:Vector2)throws->Sample {try sample(uv)}
 func leafDP(_ ring:[Int],arrays:[[Vector2]],initialCandidates:Int)throws->[[Int]] {
  var stats=Stats();stats.dpCandidates=initialCandidates;return try sharedDP(ring,arrays,&stats)
 }
#endif

}
#else
import Foundation
import CryptoKit

/// Detached /6 geometry policy. V5 type name is compatibility-only. NOT_VISUALLY_ACCEPTED. No owner or renderer authority.
struct SelectedHoleMappedMeshV5 {
 typealias Q = BoundedRational
 enum Failure: Error, Equatable {
  case input, geometry, attributes, atlas, arithmetic, nonmanifold, nonDisk
  case faceBudget, ringBudget, insertBudget, cavityBudget, growthBudget, dpBudget, insertUnionBudget
  case overlayPairBudget, overlayCellBudget, overlayVertexBudget, overlayTriangleBudget
  case semanticCap, physicalInterior, physicalMutation, capRemoved, noGrowth
  case noSharedTriangulation, insertGeometry, uvPointOutside, uvPointNonunique, duplicateUV, uvOverlap, weights
  case canonicalCell, canonicalMapNonunique, diskIncidence, diskBoundaryEuler, overlayRepresentation, overlayPartition
 }
 enum Phase: String { case ringValidation, witnessExpansion, sharedDP, sharedInsertion, overlay, overlayInsertion }
 struct Policy: Equatable {
  let maximumFaces=192, maximumRing=64, maximumInsertions=64, maximumCavities=16, maximumGrowth=8, maximumDP=100000
  let maximumInsertionFaces=4, maximumInsertionRing=6
  let maximumPairs=4096, maximumCells=512, maximumNewVertices=256, maximumReplacementTriangles=1024
  let attributeVersion="original-atlas-vertex-resampling-no-raster-equivalence/2"
  var identity:String {"selected-hole-compatible-cavity-first-valid/6-detached-local-insertion-r1|NOT_VISUALLY_ACCEPTED|faces192-ring64-inserts64-cavities16-growth8-dp100000|pairs4096-cells512-new256-tri1024|rational4096-temporary8193-RNE|canonical=(i,i*i)|ordered-products-and-adds|Float=actual-MCV,reinsert-exact-Float-UV-and-world-via-Double,Steiner-exact-Float-ring-via-Double|UVFloat=cast|ringValidator=OrientedBoundaryDomain|reinsertion=bounded-rational|cellCorners12|growth=witness-adjacent-original-interior-star-enclosed-nonphysical-completion|insertion=shared-containing-union-invalid-child-edge-expansion-faces4-ring6|completion=indexed-monotonic-seed-unique-push|failure=explicit-local-only|\(attributeVersion)"}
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
  var enclosedSeedScans=0,enclosedPendingPushes=0,enclosedEdgeChecks=0
  var originalBadFaces=[Int](), dpCandidates=0, diagonalRepresentationChecks=0, growthRounds=0
  var insertedVertices=[Int](), regions=[Region](), selectedFaceCounts=[Int]()
  var witnessPairTests=0, witnessStarVertexVisits=0, witnessStarFaceVisits=0
  var overlayPairTests=0, overlayCells=0, newVertices=0, removedFaces=0
  var changedOriginalVertices=[Int](), maximumOriginalDisplacement=0.0
 }
 struct Geometry {
  let boundary:[Vector2], world:[Vector2], worldFloat:[Vector2], uv:[Vector2], uvFloat:[Vector2], triangles:[[Int]]
  let samples:[Sample], stats:Stats, source:String, reference:String, policy:String, digest:String, minimums:[Double]
  let lineage:SelectedHoleGeometricLineage
  fileprivate let validated:Bool
 }
 struct Attributes { let lambda:[Float], regionShape:[Float], boundaryDistance:[Float], sourceRows:[Sample], digest:String }
 private struct Mesh {
  var w:[Vector2],f:[Vector2],uv:[Vector2],versions:[Int],actions=[SelectedHoleGeometricLineage.Action]()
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
 init(_ p:PreparedApprovedHoleGeometry)throws {
  prepared=p;let c=p.content,loops=c.loops.map{Array($0.start..<($0.start+$0.count))}
  guard loops.count==2 else {throw Failure.input}
  physical=try OrientedBoundaryDomain(outer:loops[0],holes:[loops[1]])
  body=try OrientedBoundaryDomain(outer:Array(2..<(loops[0].count-2)),holes:[loops[1]])
  nozzle=try OrientedBoundaryDomain(outer:c.nozzleMembers)
  boundaryEdges=Set(loops.flatMap{ids in ids.indices.map{HoleGeometryKernel.Edge(a:ids[$0],b:ids[($0+1)%ids.count])}})
  topology=Self.setup(c.mapping.triangles,c.mapping.uv.count)
  _=try certify(c.mapping.uv,c.mapping.triangles,uv:true)
  _=try certify(Self.float(c.mapping.uv),c.mapping.triangles,uv:true)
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
 private func certify(_ p:[Vector2],_ triangles:[[Int]],uv:Bool)throws->Double {
  guard p.count>=c.frames.standard.count,p.count<=c.mapping.uv.count+policy.maximumNewVertices,p.allSatisfy(HoleGeometryKernel.finite),triangles.count<=c.mapping.triangles.count+policy.maximumReplacementTriangles else {throw Failure.input}
  _=try HoleGeometryKernel.validateTopology(triangles,boundary:boundaryEdges,boundaryCount:c.frames.standard.count,totalCount:p.count)
  try physical.validate(in:p,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)
  if !uv {for d in [body,nozzle] {try d.validate(in:p,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)}}
  var minimum=Double.infinity,sum=0.0
  for t in triangles {let a=Self.det(p[t[0]],p[t[1]],p[t[2]]);guard a.isFinite,a>PreparedApprovedHoleGeometry.areaTolerance,try HoleV2Dyadic.sign(p[t[0]],p[t[1]],p[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)>0 else {throw Failure.geometry};minimum=min(minimum,a);sum += a*0.5}
  let area=try physical.signedMeasure(in:p).area
  guard abs(sum-area)<=PreparedApprovedHoleGeometry.partitionTolerance else {throw Failure.geometry};return minimum
 }
 private func badFaces(_ mesh:Mesh)throws->[Int] {
  var out=[Int]()
  for (i,t) in c.mapping.triangles.enumerated() {
   var bad=false
   for ps in [mesh.w,mesh.f] {if Self.det(ps[t[0]],ps[t[1]],ps[t[2]])<=PreparedApprovedHoleGeometry.areaTolerance {bad=true;break};if try HoleV2Dyadic.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)<=0 {bad=true;break}}
   if bad {out.append(i)}
  };return out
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
    stats.dpCandidates += 1;guard stats.dpCandidates<=policy.maximumDP else {throw Failure.dpBudget}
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
  let parentVersions=t.map{mesh.versions[$0]},floatParentVersions=ft.map{mesh.versions[$0]}
  mesh.w[vertex]=z;mesh.f[vertex]=fz;mesh.versions[vertex] += 1
  mesh.actions.append(.init(targetVertex:vertex,targetVersion:mesh.versions[vertex],kind:.reinsertOrderedDoubleAndExactAuthoritativeFloat,parents:t,parentVersions:parentVersions,weights:qs,weightsDouble:roundedWeights,floatParents:ft,floatParentVersions:floatParentVersions,floatWeights:fqs,worldDouble:z,worldFloat:fz))
  var removed=Set(hits.map{$0.0});let floatRemoved=Set(floatHits.map{$0.0});var new=[[Int]]()
  func localFan()throws->([Int],[[Int]]) {
   guard removed.count<=policy.maximumInsertionFaces else {throw Failure.insertUnionBudget}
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
   removed.formUnion(floatRemoved);let (r,fan)=try localFan();new=fan
   stats.containingTriangleUnions.append(.init(vertex:vertex,doubleTriangles:hits.map{$0.0},floatTriangles:floatHits.map{$0.0},removedTriangles:removed.sorted(),ring:r,replacementTriangles:new.count))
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
  var badEdges=try failedEdges(new),rounds=[ExpansionRound]()
  while !badEdges.isEmpty {
   var added=Set<Int>()
   for edge in badEdges {
    var incident=[Int]()
    for (i,t) in triangles.enumerated() {stats.insertionNeighborFaceTests += 1;if t.contains(edge.a) && t.contains(edge.b) {incident.append(i)}}
    guard incident.count==2 else {throw Failure.insertGeometry}
    added.formUnion(Set(incident).subtracting(removed))
   }
   guard !added.isEmpty else {throw Failure.insertGeometry}
   removed.formUnion(added);let (r,fan)=try localFan();new=fan
   rounds.append(.init(badEdges:badEdges.map{[$0.a,$0.b]},added:added.sorted(),removed:removed.sorted(),ring:r))
   badEdges=try failedEdges(new)
  }
  if !rounds.isEmpty {stats.insertionChildEdgeExpansions.append(.init(vertex:vertex,rounds:rounds))}
  guard stats.insertedVertices.count<policy.maximumInsertions else {throw Failure.insertBudget};stats.insertedVertices.append(vertex)
  return triangles.enumerated().filter{!removed.contains($0.offset)}.map{$0.element}+new
 }
 private func diskCertificate(_ r:[Int],_ triangles:[[Int]],_ mesh:Mesh)throws->[Double] {
  let boundary=Set(Self.edges(r));var incidence=[Edge:[Edge]](),used=Set<Int>()
  for t in triangles {used.formUnion(t);for e in Self.edges(t) {incidence[e.undirected,default:[]].append(e)}}
  var exposed=Set<Edge>()
  for es in incidence.values {if es.count==1 {exposed.insert(es[0])}else {guard es.count==2,es[0]==es[1].reversed else {throw Failure.diskIncidence}}}
  guard exposed==boundary,used.count-incidence.count+triangles.count==1 else {throw Failure.diskBoundaryEuler}
  var minimums=[Double]()
  for ps in [mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)] {
   let area=try ringDomain(r,ps);var minimum=Double.infinity,sum=0.0
   for t in triangles {let value=Self.det(ps[t[0]],ps[t[1]],ps[t[2]]);guard value>PreparedApprovedHoleGeometry.areaTolerance,try HoleV2Dyadic.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)>0 else {throw Failure.overlayRepresentation};minimum=min(minimum,value);sum += value/2}
   guard abs(sum-area)<=PreparedApprovedHoleGeometry.partitionTolerance else {throw Failure.overlayPartition};minimums.append(minimum)
  };return minimums
 }
 private func intersection(_ polygon:[Point],_ clip:[Point])throws->[Point] {
  var poly=polygon
  for i in clip.indices {let a=clip[i],b=clip[(i+1)%clip.count];var out=[Point]();if poly.isEmpty {return []}
   for j in poly.indices {let u=poly[j],v=poly[(j+1)%poly.count],du=try Self.qdet(a,b,u),dv=try Self.qdet(a,b,v)
    if du.sign>=0 {out.append(u)}
    if du.sign*dv.sign<0 {
     let t=try du.divided(by:du.subtracting(dv))
     let dx=try v.x.subtracting(u.x).multiplied(by:t),dy=try v.y.subtracting(u.y).multiplied(by:t)
     out.append(Point(x:try u.x.adding(dx),y:try u.y.adding(dy)))
    }
   }
   var clean=[Point]();for p in out {if clean.last != p {clean.append(p)}};if clean.count>1,clean.first==clean.last {clean.removeLast()};poly=clean
   // Intersection of two triangles has at most six distinct corners; retain collinear subdivision points.
   guard poly.count<=12 else {throw Failure.canonicalCell}
  };return poly
 }
 private func cellTriangles(_ poly:[Point])throws->[[Int]] {
  let k=poly.count;guard k>=3,k<=12 else {throw Failure.canonicalCell};var dp=[Edge:[[Int]]]()
  for i in 0..<(k-1) {dp[Edge(a:i,b:i+1)]=[]}
  for length in 2..<k {for i in 0..<(k-length) {let j=i+length
   for m in (i+1)..<j {if let left=dp[Edge(a:i,b:m)],let right=dp[Edge(a:m,b:j)],try Self.qdet(poly[i],poly[m],poly[j]).sign>0 {dp[Edge(a:i,b:j)]=left+right+[[i,m,j]];break}}
  }}
  guard let out=dp[Edge(a:0,b:k-1)] else {throw Failure.canonicalCell};return out
 }
 private func mapPoint(_ p:Point,_ canonical:[Int:Point],_ triangles:[[Int]],_ array:[Vector2],record:(([Int],[Q])->Void)?=nil)throws->Vector2 {
  var hits=[Point]()
  for t in triangles {let a=canonical[t[0]]!,b=canonical[t[1]]!,c=canonical[t[2]]!,den=try Self.qdet(a,b,c)
   let weights=[try Self.qdet(p,b,c).divided(by:den),try Self.qdet(a,p,c).divided(by:den),try Self.qdet(a,b,p).divided(by:den)]
   if weights.allSatisfy({$0.sign>=0}) {
    var x=Q(0),y=Q(0)
    for (i,weight) in zip(t,weights) {let px=try Q(exactly:array[i].x).multiplied(by:weight),py=try Q(exactly:array[i].y).multiplied(by:weight);x=try x.adding(px);y=try y.adding(py)}
    if hits.isEmpty {record?(t,weights)}
    hits.append(Point(x:x,y:y))
   }
  }
  guard let p=hits.first,hits.allSatisfy({$0==p}) else {throw Failure.canonicalMapNonunique}
  return Vector2(x:try p.x.toDouble(),y:try p.y.toDouble())
 }
 private func overlay(_ r:[Int],_ mesh:inout Mesh,_ stats:inout Stats)throws->([[Int]],[[Int]],[[Int]]) {
  let canonical=Dictionary(uniqueKeysWithValues:r.enumerated().map{($0.element,Point(x:Q($0.offset),y:Q($0.offset*$0.offset)))})
  let worldTriangles=try sharedDP(r,[mesh.w,mesh.f],&stats),uvTriangles=try sharedDP(r,[mesh.uv,Self.float(mesh.uv)],&stats)
  var index=Dictionary(uniqueKeysWithValues:canonical.map{($0.value,$0.key)}),triangles=[[Int]]()
  for ta in worldTriangles {for tb in uvTriangles {
   stats.overlayPairTests += 1;guard stats.overlayPairTests<=policy.maximumPairs else {throw Failure.overlayPairBudget}
   var poly=try intersection(ta.map{canonical[$0]!},tb.map{canonical[$0]!})
   if poly.count<3 {continue};var area=Q(0)
   for i in poly.indices {area=try area.adding(Self.qdet(poly[0],poly[i],poly[(i+1)%poly.count]))}
   if area.isZero {continue}
   stats.overlayCells += 1;guard stats.overlayCells<=policy.maximumCells else {throw Failure.overlayCellBudget}
   var start=0;for i in 1..<poly.count {if try Self.pointLess(poly[i],poly[start]) {start=i}}
   poly=Array(poly[start...])+Array(poly[..<start]);var ids=[Int]()
   for p in poly {
    if index[p]==nil {
     guard stats.newVertices<policy.maximumNewVertices else {throw Failure.overlayVertexBudget}
     let v=mesh.w.count;index[p]=v;stats.newVertices += 1
     var parents=[Int](),floatParents=[Int](),weights=[Q](),floatWeights=[Q]()
     let wd=try mapPoint(p,canonical,worldTriangles,mesh.w,record:{parents=$0;weights=$1}),wf=try mapPoint(p,canonical,worldTriangles,mesh.f,record:{floatParents=$0;floatWeights=$1}),u=try mapPoint(p,canonical,uvTriangles,mesh.uv)
     guard parents.count==3,weights.count==3 else {throw SelectedHoleGeometricLineage.Failure.missingParents}
     guard parents==floatParents,weights==floatWeights else {throw SelectedHoleGeometricLineage.Failure.inconsistentParents}
     let target=mesh.w.count,parentVersions=parents.map{mesh.versions[$0]},floatParentVersions=floatParents.map{mesh.versions[$0]}
     mesh.w.append(wd);mesh.f.append(Self.float([wf])[0]);mesh.uv.append(u);mesh.versions.append(0)
     mesh.actions.append(.init(targetVertex:target,targetVersion:0,kind:.overlayExactDoubleAndActualFloat,parents:parents,parentVersions:parentVersions,weights:weights,weightsDouble:try weights.map{try $0.toDouble()},floatParents:floatParents,floatParentVersions:floatParentVersions,floatWeights:floatWeights,worldDouble:wd,worldFloat:mesh.f[target]))
    };ids.append(index[p]!)
   }
   triangles += try cellTriangles(poly).map{$0.map{ids[$0]}}
   guard triangles.count<=policy.maximumReplacementTriangles else {throw Failure.overlayTriangleBudget}
  }};return (triangles,worldTriangles,uvTriangles)
 }
 private func permitGrowth(_ error:Error)throws {
  guard let e=error as? OrientedBoundaryDomain.Failure else {throw error}
  switch e {case .wrongWinding,.zeroEdge,.crossingOrTouching,.holeOutsideOuter,.nonpositiveArea:return;default:throw error}
 }
 private func permitOverlay(_ error:Error)throws {
  guard let e=error as? Failure else {throw error}
  switch e {case .noSharedTriangulation,.insertGeometry,.uvPointOutside,.uvPointNonunique,.duplicateUV,.uvOverlap:return;default:throw error}
 }
 // Ring witnesses derive outside original faces from topology, never shape/index literals.
 // Existing ring/growth caps bound pair tests to 8 * 4 * 64 * 61 / 2 = 62464.
 // Original incidence bounds star work; the next iteration retains face/cap/disk checks.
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
 func realize(_ boundary:[Vector2])throws->Geometry {try realize(boundary,beforePhase:{_ in})}
 private func realize(_ boundary:[Vector2],beforePhase:(Phase)throws->Void)throws->Geometry {
  guard boundary.count==c.frames.standard.count,boundary.allSatisfy(HoleGeometryKernel.finite) else {throw Failure.input}
  for ps in [boundary,Self.float(boundary)] {for domain in [physical,body,nozzle] {try domain.validate(in:ps,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)}}
  var mesh=Mesh(w:HoleGeometryKernel.map(boundary,mapping:c.mapping,float:false),f:HoleGeometryKernel.map(boundary,mapping:c.mapping,float:true),uv:c.mapping.uv),stats=Stats()
  let original=mesh,originalCount=mesh.w.count,n=boundary.count,cap=Edge(a:c.bodyFluidCap.a,b:c.bodyFluidCap.b).undirected
  stats.originalBadFaces=try badFaces(mesh)
  var selected=Set(stats.originalBadFaces),replacement=[[Int]]()
  if !selected.isEmpty {
   for i in selected.sorted() {for v in c.mapping.triangles[i] where v>=n {selected.formUnion(topology.byVertex[v])}}
   var prepared=[(Set<Int>,[Int],[Int])]()
   for growth in 0...policy.maximumGrowth {
    stats.growthRounds=growth;guard selected.count<=policy.maximumFaces else {throw Failure.faceBudget}
    guard Set(topology.byEdge[cap] ?? []).intersection(selected).count<=1 else {throw Failure.semanticCap}
    let rs=regions(selected);guard rs.count<=policy.maximumCavities else {throw Failure.cavityBudget};stats.selectedFaceCounts.append(selected.count);prepared=[];var failed:Set<Int>?
    for faces in rs {
     do {
      let r=try ring(faces);guard r.count<=policy.maximumRing else {throw Failure.ringBudget}
      try beforePhase(.ringValidation)
      for ps in [mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)] {_=try ringDomain(r,ps)}
      let interior=Set(faces.flatMap{c.mapping.triangles[$0]}).subtracting(r).sorted()
      guard interior.allSatisfy({$0>=n}) else {throw Failure.physicalInterior}
      guard prepared.reduce(0,{$0+$1.2.count})+interior.count<=policy.maximumInsertions else {throw Failure.insertBudget}
      prepared.append((faces,r,interior))
     } catch {try permitGrowth(error);failed=faces;break}
    }
    guard let faces=failed else {break}
    guard growth<policy.maximumGrowth else {throw Failure.growthBudget}
    try beforePhase(.witnessExpansion)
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
   for (faces,r,interior) in prepared {
    var trialStats=stats,trial=mesh,triangles=[[Int]](),minimums=[Double](),fallback:String?,worldTriangles=[[Int]](),uvTriangles=[[Int]]()
    do {
     try beforePhase(.sharedDP);triangles=try sharedDP(r,[trial.w,trial.f,trial.uv,Self.float(trial.uv)],&trialStats);minimums=try diskCertificate(r,triangles,trial)
     for v in interior {try beforePhase(.sharedInsertion);triangles=try insert(v,&trial,triangles,&trialStats)}
     _=try diskCertificate(r,triangles,trial)
    } catch {try permitOverlay(error);fallback=String(describing:error)}
    stats.dpCandidates=trialStats.dpCandidates;stats.diagonalRepresentationChecks=trialStats.diagonalRepresentationChecks
    stats.doubleUVFaceTests=trialStats.doubleUVFaceTests;stats.floatUVFaceTests=trialStats.floatUVFaceTests;stats.insertionNeighborFaceTests=trialStats.insertionNeighborFaceTests
    let method:String
    if fallback==nil {
     mesh=trial;stats.insertedVertices=trialStats.insertedVertices
     stats.containingTriangleUnions=trialStats.containingTriangleUnions;stats.insertionChildEdgeExpansions=trialStats.insertionChildEdgeExpansions;method="shared-DP"
    }
    else {
     try beforePhase(.overlay);let result=try overlay(r,&mesh,&stats);triangles=result.0;worldTriangles=result.1;uvTriangles=result.2;minimums=try diskCertificate(r,triangles,mesh);method="exact-overlay"
     for v in interior {try beforePhase(.overlayInsertion);triangles=try insert(v,&mesh,triangles,&stats)}
     _=try diskCertificate(r,triangles,mesh)
    }
    stats.regions.append(Region(faces:faces.sorted(),ring:r,originalInterior:interior,method:method,fallback:fallback,stage1Minimums:minimums,worldTriangles:worldTriangles,uvTriangles:uvTriangles));replacement += triangles
    guard replacement.count<=policy.maximumReplacementTriangles else {throw Failure.overlayTriangleBudget}
   }
  }
  let triangles=c.mapping.triangles.enumerated().filter{!selected.contains($0.offset)}.map{$0.element}+replacement
  stats.removedFaces=selected.count
  for i in 0..<originalCount {
   stats.maximumOriginalDisplacement=max(stats.maximumOriginalDisplacement,max(abs(mesh.w[i].x-original.w[i].x),abs(mesh.w[i].y-original.w[i].y)))
   if !Self.same(mesh.w[i],original.w[i]) {stats.changedOriginalVertices.append(i)}
  }
  guard (0..<n).allSatisfy({Self.same(mesh.w[$0],boundary[$0]) && Self.same(mesh.f[$0],original.f[$0])}) else {throw Failure.physicalMutation}
  guard triangles.contains(where:{Self.edges($0).map{$0.undirected}.contains(cap)}) else {throw Failure.capRemoved}
  let uf=Self.float(mesh.uv),minimums=[try certify(mesh.w,triangles,uv:false),try certify(mesh.f,triangles,uv:false),try certify(mesh.uv,triangles,uv:true),try certify(uf,triangles,uv:true)]
  let samples=try (originalCount..<mesh.uv.count).map{try sample(mesh.uv[$0])}
  let source=prepared.preparationReceipt.resourceSHA256,reference=prepared.referenceIdentity
  var encoding=Encoding();encoding.string("hole-v5-geometry-counted-be-bits/1");encoding.string(source);encoding.string(reference);encoding.string(policy.identity)
  for p in [boundary,mesh.w,mesh.f,mesh.uv,uf] {encoding.points(p)};encoding.u(UInt64(triangles.count));for t in triangles {encoding.ints(t)}
  encoding.u(UInt64(samples.count));for s in samples {encoding.u(UInt64(s.face));encoding.ints(s.vertices);encoding.doubles(s.weights);encoding.points([s.uv])}
  encoding.ints(stats.originalBadFaces);encoding.ints(stats.changedOriginalVertices);encoding.ints(stats.insertedVertices);encoding.u(UInt64(stats.dpCandidates));encoding.u(UInt64(stats.overlayPairTests));encoding.u(UInt64(stats.overlayCells));encoding.u(UInt64(stats.newVertices));encoding.u(UInt64(stats.regions.count))
  for r in stats.regions {encoding.ints(r.faces);encoding.ints(r.ring);encoding.ints(r.originalInterior);encoding.string(r.method);encoding.string(r.fallback ?? "")}
  let digest=encoding.hash
  guard mesh.versions.count==mesh.w.count,mesh.actions.count==stats.newVertices+stats.insertedVertices.count,mesh.actions.count<=policy.maximumNewVertices+policy.maximumInsertions else {throw SelectedHoleGeometricLineage.Failure.inconsistentCounts}
  let lineage=SelectedHoleGeometricLineage(geometryDigest:digest,physicalCount:n,originalRenderCount:originalCount,initialWorld:original.w,initialWorldFloat:original.f,actions:mesh.actions,finalVersions:mesh.versions,finalWorld:mesh.w,finalWorldFloat:mesh.f,uvFloat:uf,triangles:triangles)
  return Geometry(boundary:boundary,world:mesh.w,worldFloat:mesh.f,uv:mesh.uv,uvFloat:uf,triangles:triangles,samples:samples,stats:stats,source:source,reference:reference,policy:policy.identity,digest:digest,minimums:minimums,lineage:lineage,validated:true)
 }
 private func sample(_ uv:Vector2)throws->Sample {
  var hits=[Sample]()
  for (i,t) in c.mapping.triangles.enumerated() {let a=c.mapping.uv[t[0]],b=c.mapping.uv[t[1]],d=c.mapping.uv[t[2]]
   if uv.x<min(a.x,b.x,d.x) || uv.x>max(a.x,b.x,d.x) || uv.y<min(a.y,b.y,d.y) || uv.y>max(a.y,b.y,d.y) {continue}
   let signs=[try HoleV2Dyadic.sign(uv,b,d),try HoleV2Dyadic.sign(a,uv,d),try HoleV2Dyadic.sign(a,b,uv)]
   if signs.contains(where:{$0<0}) {continue}
   let den=Self.det(a,b,d),w=[Self.det(uv,b,d)/den,Self.det(a,uv,d)/den,Self.det(a,b,uv)/den]
   guard w.allSatisfy({$0.isFinite && $0>=0 && $0<=1}),abs(w.reduce(0,+)-1)<=1e-12 else {throw Failure.arithmetic}
   let q=a*w[0]+b*w[1]+d*w[2];guard abs(q.x-uv.x)<=1e-12,abs(q.y-uv.y)<=1e-12 else {throw Failure.arithmetic}
   hits.append(.init(face:i,vertices:t,weights:w,uv:uv))
  }
  guard let first=hits.first else {throw Failure.atlas}
  if hits.count>1 {let common=hits.dropFirst().reduce(Set(first.vertices)){$0.intersection($1.vertices)};guard !common.isEmpty else {throw Failure.atlas};for h in hits {for (v,w) in zip(h.vertices,h.weights) where !common.contains(v) {guard w==0 else {throw Failure.arithmetic}}}}
  return first
 }
 struct Encoding {
  var data=Data()
  mutating func u(_ x:UInt64) {for s in stride(from:56,through:0,by:-8) {data.append(UInt8(truncatingIfNeeded:x>>s))}}
  mutating func string(_ x:String) {let b=Array(x.utf8);u(UInt64(b.count));data.append(contentsOf:b)}
  mutating func points(_ x:[Vector2]) {u(UInt64(x.count));for p in x {u(p.x.bitPattern);u(p.y.bitPattern)}}
  mutating func ints(_ x:[Int]) {u(UInt64(x.count));for i in x {u(UInt64(i))}}
  mutating func floats(_ x:[Float]) {u(UInt64(x.count));for f in x {u(UInt64(f.bitPattern))}}
  mutating func doubles(_ x:[Double]) {u(UInt64(x.count));for d in x {u(d.bitPattern)}}
  var hash:String {SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()}
 }
 func attributes(_ geometry:Geometry,boundaryLambda:[Float],displayShapes:[Float],lambdaMax:Float)throws->Attributes {
  guard geometry.validated,geometry.reference==prepared.referenceIdentity,geometry.policy==policy.identity,boundaryLambda.count==c.frames.standard.count,displayShapes.count==2,lambdaMax.isFinite,lambdaMax>=1,boundaryLambda.allSatisfy({$0.isFinite && $0>=0 && $0<=lambdaMax}),displayShapes.allSatisfy({$0.isFinite && $0>=(-1) && $0<=1}) else {throw Failure.attributes}
  var lambda=boundaryLambda.map{min($0,lambdaMax)},shape=c.renderRegionByVertex.map {displayShapes[$0]},distance=c.mapping.boundaryDistance.map{Float($0)}
  for row in c.mapping.meanValueWeights {var v:Float=0;for (i,w) in zip(row.indices,row.weights) {v += min(boundaryLambda[i],lambdaMax)*Float(w)};lambda.append(min(max(v,1),lambdaMax))}
  for row in geometry.samples {var l:Double=0,s:Double=0,d:Double=0
   for (i,w) in zip(row.vertices,row.weights) {l += Double(lambda[i])*w;s += Double(shape[i])*w;d += Double(distance[i])*w}
   guard l.isFinite,s.isFinite,d.isFinite else {throw Failure.attributes};lambda.append(Float(l));shape.append(Float(s));distance.append(Float(d))
  }
  guard lambda.count==geometry.world.count,shape.count==lambda.count,distance.count==lambda.count,lambda.allSatisfy({$0.isFinite && $0>=0 && $0<=lambdaMax}),shape.allSatisfy({$0.isFinite && $0>=(-1) && $0<=1}),distance.allSatisfy({$0.isFinite && $0>=0 && $0<=1}) else {throw Failure.attributes}
  var encoding=Encoding();encoding.string("hole-v2-attributes-counted-be-bits/1");encoding.string(geometry.digest);encoding.string(policy.attributeVersion);encoding.floats(lambda);encoding.floats(shape);encoding.floats(distance)
  return .init(lambda:lambda,regionShape:shape,boundaryDistance:distance,sourceRows:geometry.samples,digest:encoding.hash)
 }
#if HOLE_V5_LEAF
 func leafRealizeFault(_ boundary:[Vector2],phase:Phase,fault:Error,attempts:inout Int)throws->Geometry {
  try realize(boundary,beforePhase:{p in if p==phase {attempts += 1;throw fault}})
 }
 func leafCertify(_ positions:[Vector2],triangles:[[Int]],uv:Bool)throws->Double {try certify(positions,triangles,uv:uv)}
 func leafCell(_ points:[Vector2])throws->[[Int]] {try cellTriangles(points.map{try Self.qpoint($0)})}
 func leafSample(_ uv:Vector2)throws->Sample {try sample(uv)}
 func leafDP(_ ring:[Int],arrays:[[Vector2]],initialCandidates:Int)throws->[[Int]] {
  var stats=Stats();stats.dpCandidates=initialCandidates;return try sharedDP(ring,arrays,&stats)
 }
#endif

}

#endif
#else
#if BALLOON_LOCAL_NECK_MATERIAL_EXPERIMENT && BALLOON_SINGLE_INVENTORY_DOMAIN_EXPERIMENT && BALLOON_APPROVED_HOLE_GEOMETRY_PREPARATION_EXPERIMENT
import Foundation
import CryptoKit

/// Detached immutable geometry demonstrator. NOT_VISUALLY_ACCEPTED. No owner or renderer authority.
struct SelectedHoleMappedMeshV5 {
 typealias Q = BoundedRational
 enum Failure: Error, Equatable {
  case input, geometry, attributes, atlas, arithmetic, nonmanifold, nonDisk
  case faceBudget, ringBudget, insertBudget, cavityBudget, growthBudget, dpBudget
  case overlayPairBudget, overlayCellBudget, overlayVertexBudget, overlayTriangleBudget
  case semanticCap, physicalInterior, physicalMutation, capRemoved, noGrowth
  case noSharedTriangulation, insertGeometry, uvPointOutside, uvPointNonunique, duplicateUV, uvOverlap, weights
  case canonicalCell, canonicalMapNonunique, diskIncidence, diskBoundaryEuler, overlayRepresentation, overlayPartition
 }
 enum Phase: String { case ringValidation, witnessExpansion, sharedDP, sharedInsertion, overlay, overlayInsertion }
 struct Policy: Equatable {
  let maximumFaces=128, maximumRing=64, maximumInsertions=64, maximumCavities=8, maximumGrowth=8, maximumDP=100000
  let maximumPairs=4096, maximumCells=512, maximumNewVertices=256, maximumReplacementTriangles=1024
  let attributeVersion="original-atlas-vertex-resampling-no-raster-equivalence/2"
  var identity:String {"selected-hole-compatible-cavity-first-valid/5-detached-witness-growth-r2|NOT_VISUALLY_ACCEPTED|faces128-ring64-inserts64-cavities8-growth8-dp100000|pairs4096-cells512-new256-tri1024|rational4096-temporary8193-RNE|canonical=(i,i*i)|ordered-products-and-adds|Float=actual-MCV,reinsert-cast-Double,Steiner-exact-Float-ring-via-Double|UVFloat=cast|ringValidator=OrientedBoundaryDomain|reinsertion=bounded-rational|cellCorners12|growth=witness-adjacent-original-interior-star|failure=explicit-local-only|\(attributeVersion)"}
 }
 struct Sample: Equatable { let face:Int, vertices:[Int], weights:[Double], uv:Vector2 }
 struct Region: Equatable {
  let faces:[Int], ring:[Int], originalInterior:[Int], method:String, fallback:String?
  let stage1Minimums:[Double], worldTriangles:[[Int]], uvTriangles:[[Int]]
 }
 struct Stats: Equatable {
  var originalBadFaces=[Int](), dpCandidates=0, diagonalRepresentationChecks=0, growthRounds=0
  var insertedVertices=[Int](), regions=[Region](), selectedFaceCounts=[Int]()
  var witnessPairTests=0, witnessStarVertexVisits=0, witnessStarFaceVisits=0
  var overlayPairTests=0, overlayCells=0, newVertices=0, removedFaces=0
  var changedOriginalVertices=[Int](), maximumOriginalDisplacement=0.0
 }
 struct Geometry {
  let boundary:[Vector2], world:[Vector2], worldFloat:[Vector2], uv:[Vector2], uvFloat:[Vector2], triangles:[[Int]]
  let samples:[Sample], stats:Stats, source:String, reference:String, policy:String, digest:String, minimums:[Double]
  fileprivate let validated:Bool
 }
 struct Attributes { let lambda:[Float], regionShape:[Float], boundaryDistance:[Float], sourceRows:[Sample], digest:String }
 private struct Mesh { var w:[Vector2], f:[Vector2], uv:[Vector2] }
 private struct Point: Hashable { let x:Q,y:Q }
 private struct Edge: Hashable { let a:Int,b:Int; var reversed:Self{Self(a:b,b:a)}; var undirected:Self{a<b ? self:reversed} }
 private struct Topology { let byVertex:[Set<Int>], byEdge:[Edge:[Int]], adjacent:[Set<Int>] }
 let prepared:PreparedApprovedHoleGeometry
 let policy=Policy()
 private var c:PreparedApprovedHoleGeometry.Content {prepared.content}
 private let physical:OrientedBoundaryDomain, body:OrientedBoundaryDomain, nozzle:OrientedBoundaryDomain
 private let boundaryEdges:Set<HoleGeometryKernel.Edge>
 private let topology:Topology
 init(_ p:PreparedApprovedHoleGeometry)throws {
  prepared=p;let c=p.content,loops=c.loops.map{Array($0.start..<($0.start+$0.count))}
  guard loops.count==2 else {throw Failure.input}
  physical=try OrientedBoundaryDomain(outer:loops[0],holes:[loops[1]])
  body=try OrientedBoundaryDomain(outer:Array(2..<(loops[0].count-2)),holes:[loops[1]])
  nozzle=try OrientedBoundaryDomain(outer:c.nozzleMembers)
  boundaryEdges=Set(loops.flatMap{ids in ids.indices.map{HoleGeometryKernel.Edge(a:ids[$0],b:ids[($0+1)%ids.count])}})
  topology=Self.setup(c.mapping.triangles,c.mapping.uv.count)
  _=try certify(c.mapping.uv,c.mapping.triangles,uv:true)
  _=try certify(Self.float(c.mapping.uv),c.mapping.triangles,uv:true)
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
 private func certify(_ p:[Vector2],_ triangles:[[Int]],uv:Bool)throws->Double {
  guard p.count>=c.frames.standard.count,p.count<=c.mapping.uv.count+policy.maximumNewVertices,p.allSatisfy(HoleGeometryKernel.finite),triangles.count<=c.mapping.triangles.count+policy.maximumReplacementTriangles else {throw Failure.input}
  _=try HoleGeometryKernel.validateTopology(triangles,boundary:boundaryEdges,boundaryCount:c.frames.standard.count,totalCount:p.count)
  try physical.validate(in:p,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)
  if !uv {for d in [body,nozzle] {try d.validate(in:p,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)}}
  var minimum=Double.infinity,sum=0.0
  for t in triangles {let a=Self.det(p[t[0]],p[t[1]],p[t[2]]);guard a.isFinite,a>PreparedApprovedHoleGeometry.areaTolerance,try HoleV2Dyadic.sign(p[t[0]],p[t[1]],p[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)>0 else {throw Failure.geometry};minimum=min(minimum,a);sum += a*0.5}
  let area=try physical.signedMeasure(in:p).area
  guard abs(sum-area)<=PreparedApprovedHoleGeometry.partitionTolerance else {throw Failure.geometry};return minimum
 }
 private func badFaces(_ mesh:Mesh)throws->[Int] {
  var out=[Int]()
  for (i,t) in c.mapping.triangles.enumerated() {
   var bad=false
   for ps in [mesh.w,mesh.f] {if Self.det(ps[t[0]],ps[t[1]],ps[t[2]])<=PreparedApprovedHoleGeometry.areaTolerance {bad=true;break};if try HoleV2Dyadic.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)<=0 {bad=true;break}}
   if bad {out.append(i)}
  };return out
 }
 private func regions(_ selected:Set<Int>)->[Set<Int>] {
  var remaining=selected,out=[Set<Int>]()
  while let first=remaining.min() {var pending=[first],seen=Set<Int>()
   while let i=pending.popLast() {if !seen.insert(i).inserted {continue};pending += topology.adjacent[i].intersection(selected).subtracting(seen).sorted(by:>)}
   remaining.subtract(seen);out.append(seen)
  };return out
 }
 private func ring(_ faces:Set<Int>)throws->[Int] {
  var es=Set<Edge>()
  for i in faces.sorted() {for e in Self.edges(c.mapping.triangles[i]) {if es.remove(e.reversed) != nil {continue};guard es.insert(e).inserted else {throw Failure.nonmanifold}}}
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
    stats.dpCandidates += 1;guard stats.dpCandidates<=policy.maximumDP else {throw Failure.dpBudget}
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
  let p=mesh.uv[vertex];var hits=[(Int,[Int],[Int])]()
  for (i,t) in triangles.enumerated() {let a=mesh.uv[t[0]],b=mesh.uv[t[1]],c=mesh.uv[t[2]],s=[try HoleV2Dyadic.sign(a,b,p),try HoleV2Dyadic.sign(b,c,p),try HoleV2Dyadic.sign(c,a,p)];if s.min()!>=0 {hits.append((i,t,s))}}
  guard let first=hits.first else {throw Failure.uvPointOutside};guard hits.count<=2 else {throw Failure.uvPointNonunique}
  let t=first.1,a=try Self.qpoint(mesh.uv[t[0]]),b=try Self.qpoint(mesh.uv[t[1]]),c=try Self.qpoint(mesh.uv[t[2]]),qp=try Self.qpoint(p),den=try Self.qdet(a,b,c)
  let qs=[try Self.qdet(qp,b,c).divided(by:den),try Self.qdet(a,qp,c).divided(by:den),try Self.qdet(a,b,qp).divided(by:den)]
  var sum=Q(0)
  for q in qs {guard q.sign>=0,try q.compared(to:Q(1))<=0 else {throw Failure.weights};sum=try sum.adding(q)}
  guard sum==Q(1) else {throw Failure.weights}
  var z=Vector2.zero
  for (v,q) in zip(t,qs) {let weight=try q.toDouble(),x=mesh.w[v].x*weight,y=mesh.w[v].y*weight;z.x=z.x+x;z.y=z.y+y}
  guard HoleGeometryKernel.finite(z) else {throw Failure.arithmetic}
  mesh.w[vertex]=z;mesh.f[vertex]=Self.float([z])[0]
  let removed=Set(hits.map{$0.0});var new=[[Int]]()
  for (_,t,s) in hits {
   let zeros=s.indices.filter{s[$0]==0};guard zeros.count<=1 else {throw Failure.duplicateUV}
   if let j=zeros.first {let a=t[j],b=t[(j+1)%3],c=t[(j+2)%3];new += [[a,vertex,c],[vertex,b,c]]}
   else {guard hits.count==1 else {throw Failure.uvOverlap};new += [[t[0],t[1],vertex],[t[1],t[2],vertex],[t[2],t[0],vertex]]}
  }
  for ps in [mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)] {for t in new {
   guard Self.det(ps[t[0]],ps[t[1]],ps[t[2]])>PreparedApprovedHoleGeometry.areaTolerance,try HoleV2Dyadic.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)>0 else {throw Failure.insertGeometry}
  }}
  guard stats.insertedVertices.count<policy.maximumInsertions else {throw Failure.insertBudget};stats.insertedVertices.append(vertex)
  return triangles.enumerated().filter{!removed.contains($0.offset)}.map{$0.element}+new
 }
 private func diskCertificate(_ r:[Int],_ triangles:[[Int]],_ mesh:Mesh)throws->[Double] {
  let boundary=Set(Self.edges(r));var incidence=[Edge:[Edge]](),used=Set<Int>()
  for t in triangles {used.formUnion(t);for e in Self.edges(t) {incidence[e.undirected,default:[]].append(e)}}
  var exposed=Set<Edge>()
  for es in incidence.values {if es.count==1 {exposed.insert(es[0])}else {guard es.count==2,es[0]==es[1].reversed else {throw Failure.diskIncidence}}}
  guard exposed==boundary,used.count-incidence.count+triangles.count==1 else {throw Failure.diskBoundaryEuler}
  var minimums=[Double]()
  for ps in [mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)] {
   let area=try ringDomain(r,ps);var minimum=Double.infinity,sum=0.0
   for t in triangles {let value=Self.det(ps[t[0]],ps[t[1]],ps[t[2]]);guard value>PreparedApprovedHoleGeometry.areaTolerance,try HoleV2Dyadic.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)>0 else {throw Failure.overlayRepresentation};minimum=min(minimum,value);sum += value/2}
   guard abs(sum-area)<=PreparedApprovedHoleGeometry.partitionTolerance else {throw Failure.overlayPartition};minimums.append(minimum)
  };return minimums
 }
 private func intersection(_ polygon:[Point],_ clip:[Point])throws->[Point] {
  var poly=polygon
  for i in clip.indices {let a=clip[i],b=clip[(i+1)%clip.count];var out=[Point]();if poly.isEmpty {return []}
   for j in poly.indices {let u=poly[j],v=poly[(j+1)%poly.count],du=try Self.qdet(a,b,u),dv=try Self.qdet(a,b,v)
    if du.sign>=0 {out.append(u)}
    if du.sign*dv.sign<0 {
     let t=try du.divided(by:du.subtracting(dv))
     let dx=try v.x.subtracting(u.x).multiplied(by:t),dy=try v.y.subtracting(u.y).multiplied(by:t)
     out.append(Point(x:try u.x.adding(dx),y:try u.y.adding(dy)))
    }
   }
   var clean=[Point]();for p in out {if clean.last != p {clean.append(p)}};if clean.count>1,clean.first==clean.last {clean.removeLast()};poly=clean
   // Intersection of two triangles has at most six distinct corners; retain collinear subdivision points.
   guard poly.count<=12 else {throw Failure.canonicalCell}
  };return poly
 }
 private func cellTriangles(_ poly:[Point])throws->[[Int]] {
  let k=poly.count;guard k>=3,k<=12 else {throw Failure.canonicalCell};var dp=[Edge:[[Int]]]()
  for i in 0..<(k-1) {dp[Edge(a:i,b:i+1)]=[]}
  for length in 2..<k {for i in 0..<(k-length) {let j=i+length
   for m in (i+1)..<j {if let left=dp[Edge(a:i,b:m)],let right=dp[Edge(a:m,b:j)],try Self.qdet(poly[i],poly[m],poly[j]).sign>0 {dp[Edge(a:i,b:j)]=left+right+[[i,m,j]];break}}
  }}
  guard let out=dp[Edge(a:0,b:k-1)] else {throw Failure.canonicalCell};return out
 }
 private func mapPoint(_ p:Point,_ canonical:[Int:Point],_ triangles:[[Int]],_ array:[Vector2])throws->Vector2 {
  var hits=[Point]()
  for t in triangles {let a=canonical[t[0]]!,b=canonical[t[1]]!,c=canonical[t[2]]!,den=try Self.qdet(a,b,c)
   let weights=[try Self.qdet(p,b,c).divided(by:den),try Self.qdet(a,p,c).divided(by:den),try Self.qdet(a,b,p).divided(by:den)]
   if weights.allSatisfy({$0.sign>=0}) {
    var x=Q(0),y=Q(0)
    for (i,weight) in zip(t,weights) {let px=try Q(exactly:array[i].x).multiplied(by:weight),py=try Q(exactly:array[i].y).multiplied(by:weight);x=try x.adding(px);y=try y.adding(py)}
    hits.append(Point(x:x,y:y))
   }
  }
  guard let p=hits.first,hits.allSatisfy({$0==p}) else {throw Failure.canonicalMapNonunique}
  return Vector2(x:try p.x.toDouble(),y:try p.y.toDouble())
 }
 private func overlay(_ r:[Int],_ mesh:inout Mesh,_ stats:inout Stats)throws->([[Int]],[[Int]],[[Int]]) {
  let canonical=Dictionary(uniqueKeysWithValues:r.enumerated().map{($0.element,Point(x:Q($0.offset),y:Q($0.offset*$0.offset)))})
  let worldTriangles=try sharedDP(r,[mesh.w,mesh.f],&stats),uvTriangles=try sharedDP(r,[mesh.uv,Self.float(mesh.uv)],&stats)
  var index=Dictionary(uniqueKeysWithValues:canonical.map{($0.value,$0.key)}),triangles=[[Int]]()
  for ta in worldTriangles {for tb in uvTriangles {
   stats.overlayPairTests += 1;guard stats.overlayPairTests<=policy.maximumPairs else {throw Failure.overlayPairBudget}
   var poly=try intersection(ta.map{canonical[$0]!},tb.map{canonical[$0]!})
   if poly.count<3 {continue};var area=Q(0)
   for i in poly.indices {area=try area.adding(Self.qdet(poly[0],poly[i],poly[(i+1)%poly.count]))}
   if area.isZero {continue}
   stats.overlayCells += 1;guard stats.overlayCells<=policy.maximumCells else {throw Failure.overlayCellBudget}
   var start=0;for i in 1..<poly.count {if try Self.pointLess(poly[i],poly[start]) {start=i}}
   poly=Array(poly[start...])+Array(poly[..<start]);var ids=[Int]()
   for p in poly {
    if index[p]==nil {
     guard stats.newVertices<policy.maximumNewVertices else {throw Failure.overlayVertexBudget}
     let v=mesh.w.count;index[p]=v;stats.newVertices += 1
     let wd=try mapPoint(p,canonical,worldTriangles,mesh.w),wf=try mapPoint(p,canonical,worldTriangles,mesh.f),u=try mapPoint(p,canonical,uvTriangles,mesh.uv)
     mesh.w.append(wd);mesh.f.append(Self.float([wf])[0]);mesh.uv.append(u)
    };ids.append(index[p]!)
   }
   triangles += try cellTriangles(poly).map{$0.map{ids[$0]}}
   guard triangles.count<=policy.maximumReplacementTriangles else {throw Failure.overlayTriangleBudget}
  }};return (triangles,worldTriangles,uvTriangles)
 }
 private func permitGrowth(_ error:Error)throws {
  guard let e=error as? OrientedBoundaryDomain.Failure else {throw error}
  switch e {case .wrongWinding,.zeroEdge,.crossingOrTouching,.holeOutsideOuter,.nonpositiveArea:return;default:throw error}
 }
 private func permitOverlay(_ error:Error)throws {
  guard let e=error as? Failure else {throw error}
  switch e {case .noSharedTriangulation,.insertGeometry,.uvPointOutside,.uvPointNonunique,.duplicateUV,.uvOverlap:return;default:throw error}
 }
 // Ring witnesses derive outside original faces from topology, never shape/index literals.
 // Existing ring/growth caps bound pair tests to 8 * 4 * 64 * 61 / 2 = 62464.
 // Original incidence bounds star work; the next iteration retains face/cap/disk checks.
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
  return added
 }
 func realize(_ boundary:[Vector2])throws->Geometry {try realize(boundary,beforePhase:{_ in})}
 private func realize(_ boundary:[Vector2],beforePhase:(Phase)throws->Void)throws->Geometry {
  guard boundary.count==c.frames.standard.count,boundary.allSatisfy(HoleGeometryKernel.finite) else {throw Failure.input}
  for ps in [boundary,Self.float(boundary)] {for domain in [physical,body,nozzle] {try domain.validate(in:ps,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)}}
  var mesh=Mesh(w:HoleGeometryKernel.map(boundary,mapping:c.mapping,float:false),f:HoleGeometryKernel.map(boundary,mapping:c.mapping,float:true),uv:c.mapping.uv),stats=Stats()
  let original=mesh,originalCount=mesh.w.count,n=boundary.count,cap=Edge(a:c.bodyFluidCap.a,b:c.bodyFluidCap.b).undirected
  stats.originalBadFaces=try badFaces(mesh)
  var selected=Set(stats.originalBadFaces),replacement=[[Int]]()
  if !selected.isEmpty {
   for i in selected.sorted() {for v in c.mapping.triangles[i] where v>=n {selected.formUnion(topology.byVertex[v])}}
   var prepared=[(Set<Int>,[Int],[Int])]()
   for growth in 0...policy.maximumGrowth {
    stats.growthRounds=growth;guard selected.count<=policy.maximumFaces else {throw Failure.faceBudget}
    guard Set(topology.byEdge[cap] ?? []).intersection(selected).count<=1 else {throw Failure.semanticCap}
    let rs=regions(selected);guard rs.count<=policy.maximumCavities else {throw Failure.cavityBudget};stats.selectedFaceCounts.append(selected.count);prepared=[];var failed:Set<Int>?
    for faces in rs {
     do {
      let r=try ring(faces);guard r.count<=policy.maximumRing else {throw Failure.ringBudget}
      try beforePhase(.ringValidation)
      for ps in [mesh.w,mesh.f,mesh.uv,Self.float(mesh.uv)] {_=try ringDomain(r,ps)}
      let interior=Set(faces.flatMap{c.mapping.triangles[$0]}).subtracting(r).sorted()
      guard interior.allSatisfy({$0>=n}) else {throw Failure.physicalInterior}
      guard prepared.reduce(0,{$0+$1.2.count})+interior.count<=policy.maximumInsertions else {throw Failure.insertBudget}
      prepared.append((faces,r,interior))
     } catch {try permitGrowth(error);failed=faces;break}
    }
    guard let faces=failed else {break}
    guard growth<policy.maximumGrowth else {throw Failure.growthBudget}
    try beforePhase(.witnessExpansion)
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
   for (faces,r,interior) in prepared {
    var trialStats=stats,trial=mesh,triangles=[[Int]](),minimums=[Double](),fallback:String?,worldTriangles=[[Int]](),uvTriangles=[[Int]]()
    do {
     try beforePhase(.sharedDP);triangles=try sharedDP(r,[trial.w,trial.f,trial.uv,Self.float(trial.uv)],&trialStats);minimums=try diskCertificate(r,triangles,trial)
     for v in interior {try beforePhase(.sharedInsertion);triangles=try insert(v,&trial,triangles,&trialStats)}
     _=try diskCertificate(r,triangles,trial)
    } catch {try permitOverlay(error);fallback=String(describing:error)}
    stats.dpCandidates=trialStats.dpCandidates;stats.diagonalRepresentationChecks=trialStats.diagonalRepresentationChecks
    let method:String
    if fallback==nil {mesh=trial;stats.insertedVertices=trialStats.insertedVertices;method="shared-DP"}
    else {
     try beforePhase(.overlay);let result=try overlay(r,&mesh,&stats);triangles=result.0;worldTriangles=result.1;uvTriangles=result.2;minimums=try diskCertificate(r,triangles,mesh);method="exact-overlay"
     for v in interior {try beforePhase(.overlayInsertion);triangles=try insert(v,&mesh,triangles,&stats)}
     _=try diskCertificate(r,triangles,mesh)
    }
    stats.regions.append(Region(faces:faces.sorted(),ring:r,originalInterior:interior,method:method,fallback:fallback,stage1Minimums:minimums,worldTriangles:worldTriangles,uvTriangles:uvTriangles));replacement += triangles
    guard replacement.count<=policy.maximumReplacementTriangles else {throw Failure.overlayTriangleBudget}
   }
  }
  let triangles=c.mapping.triangles.enumerated().filter{!selected.contains($0.offset)}.map{$0.element}+replacement
  stats.removedFaces=selected.count
  for i in 0..<originalCount {
   stats.maximumOriginalDisplacement=max(stats.maximumOriginalDisplacement,max(abs(mesh.w[i].x-original.w[i].x),abs(mesh.w[i].y-original.w[i].y)))
   if !Self.same(mesh.w[i],original.w[i]) {stats.changedOriginalVertices.append(i)}
  }
  guard (0..<n).allSatisfy({Self.same(mesh.w[$0],boundary[$0]) && Self.same(mesh.f[$0],original.f[$0])}) else {throw Failure.physicalMutation}
  guard triangles.contains(where:{Self.edges($0).map{$0.undirected}.contains(cap)}) else {throw Failure.capRemoved}
  let uf=Self.float(mesh.uv),minimums=[try certify(mesh.w,triangles,uv:false),try certify(mesh.f,triangles,uv:false),try certify(mesh.uv,triangles,uv:true),try certify(uf,triangles,uv:true)]
  let samples=try (originalCount..<mesh.uv.count).map{try sample(mesh.uv[$0])}
  let source=prepared.preparationReceipt.resourceSHA256,reference=prepared.referenceIdentity
  var encoding=Encoding();encoding.string("hole-v5-geometry-counted-be-bits/1");encoding.string(source);encoding.string(reference);encoding.string(policy.identity)
  for p in [boundary,mesh.w,mesh.f,mesh.uv,uf] {encoding.points(p)};encoding.u(UInt64(triangles.count));for t in triangles {encoding.ints(t)}
  encoding.u(UInt64(samples.count));for s in samples {encoding.u(UInt64(s.face));encoding.ints(s.vertices);encoding.doubles(s.weights);encoding.points([s.uv])}
  encoding.ints(stats.originalBadFaces);encoding.ints(stats.changedOriginalVertices);encoding.ints(stats.insertedVertices);encoding.u(UInt64(stats.dpCandidates));encoding.u(UInt64(stats.overlayPairTests));encoding.u(UInt64(stats.overlayCells));encoding.u(UInt64(stats.newVertices));encoding.u(UInt64(stats.regions.count))
  for r in stats.regions {encoding.ints(r.faces);encoding.ints(r.ring);encoding.ints(r.originalInterior);encoding.string(r.method);encoding.string(r.fallback ?? "")}
  return Geometry(boundary:boundary,world:mesh.w,worldFloat:mesh.f,uv:mesh.uv,uvFloat:uf,triangles:triangles,samples:samples,stats:stats,source:source,reference:reference,policy:policy.identity,digest:encoding.hash,minimums:minimums,validated:true)
 }
 private func sample(_ uv:Vector2)throws->Sample {
  var hits=[Sample]()
  for (i,t) in c.mapping.triangles.enumerated() {let a=c.mapping.uv[t[0]],b=c.mapping.uv[t[1]],d=c.mapping.uv[t[2]]
   if uv.x<min(a.x,b.x,d.x) || uv.x>max(a.x,b.x,d.x) || uv.y<min(a.y,b.y,d.y) || uv.y>max(a.y,b.y,d.y) {continue}
   let signs=[try HoleV2Dyadic.sign(uv,b,d),try HoleV2Dyadic.sign(a,uv,d),try HoleV2Dyadic.sign(a,b,uv)]
   if signs.contains(where:{$0<0}) {continue}
   let den=Self.det(a,b,d),w=[Self.det(uv,b,d)/den,Self.det(a,uv,d)/den,Self.det(a,b,uv)/den]
   guard w.allSatisfy({$0.isFinite && $0>=0 && $0<=1}),abs(w.reduce(0,+)-1)<=1e-12 else {throw Failure.arithmetic}
   let q=a*w[0]+b*w[1]+d*w[2];guard abs(q.x-uv.x)<=1e-12,abs(q.y-uv.y)<=1e-12 else {throw Failure.arithmetic}
   hits.append(.init(face:i,vertices:t,weights:w,uv:uv))
  }
  guard let first=hits.first else {throw Failure.atlas}
  if hits.count>1 {let common=hits.dropFirst().reduce(Set(first.vertices)){$0.intersection($1.vertices)};guard !common.isEmpty else {throw Failure.atlas};for h in hits {for (v,w) in zip(h.vertices,h.weights) where !common.contains(v) {guard w==0 else {throw Failure.arithmetic}}}}
  return first
 }
 struct Encoding {
  var data=Data()
  mutating func u(_ x:UInt64) {for s in stride(from:56,through:0,by:-8) {data.append(UInt8(truncatingIfNeeded:x>>s))}}
  mutating func string(_ x:String) {let b=Array(x.utf8);u(UInt64(b.count));data.append(contentsOf:b)}
  mutating func points(_ x:[Vector2]) {u(UInt64(x.count));for p in x {u(p.x.bitPattern);u(p.y.bitPattern)}}
  mutating func ints(_ x:[Int]) {u(UInt64(x.count));for i in x {u(UInt64(i))}}
  mutating func floats(_ x:[Float]) {u(UInt64(x.count));for f in x {u(UInt64(f.bitPattern))}}
  mutating func doubles(_ x:[Double]) {u(UInt64(x.count));for d in x {u(d.bitPattern)}}
  var hash:String {SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()}
 }
 func attributes(_ geometry:Geometry,boundaryLambda:[Float],displayShapes:[Float],lambdaMax:Float)throws->Attributes {
  guard geometry.validated,geometry.reference==prepared.referenceIdentity,geometry.policy==policy.identity,boundaryLambda.count==c.frames.standard.count,displayShapes.count==2,lambdaMax.isFinite,lambdaMax>=1,boundaryLambda.allSatisfy({$0.isFinite && $0>=0 && $0<=lambdaMax}),displayShapes.allSatisfy({$0.isFinite && $0>=(-1) && $0<=1}) else {throw Failure.attributes}
  var lambda=boundaryLambda.map{min($0,lambdaMax)},shape=c.renderRegionByVertex.map {displayShapes[$0]},distance=c.mapping.boundaryDistance.map{Float($0)}
  for row in c.mapping.meanValueWeights {var v:Float=0;for (i,w) in zip(row.indices,row.weights) {v += min(boundaryLambda[i],lambdaMax)*Float(w)};lambda.append(min(max(v,1),lambdaMax))}
  for row in geometry.samples {var l:Double=0,s:Double=0,d:Double=0
   for (i,w) in zip(row.vertices,row.weights) {l += Double(lambda[i])*w;s += Double(shape[i])*w;d += Double(distance[i])*w}
   guard l.isFinite,s.isFinite,d.isFinite else {throw Failure.attributes};lambda.append(Float(l));shape.append(Float(s));distance.append(Float(d))
  }
  guard lambda.count==geometry.world.count,shape.count==lambda.count,distance.count==lambda.count,lambda.allSatisfy({$0.isFinite && $0>=0 && $0<=lambdaMax}),shape.allSatisfy({$0.isFinite && $0>=(-1) && $0<=1}),distance.allSatisfy({$0.isFinite && $0>=0 && $0<=1}) else {throw Failure.attributes}
  var encoding=Encoding();encoding.string("hole-v2-attributes-counted-be-bits/1");encoding.string(geometry.digest);encoding.string(policy.attributeVersion);encoding.floats(lambda);encoding.floats(shape);encoding.floats(distance)
  return .init(lambda:lambda,regionShape:shape,boundaryDistance:distance,sourceRows:geometry.samples,digest:encoding.hash)
 }
#if HOLE_V5_LEAF
 func leafRealizeFault(_ boundary:[Vector2],phase:Phase,fault:Error,attempts:inout Int)throws->Geometry {
  try realize(boundary,beforePhase:{p in if p==phase {attempts += 1;throw fault}})
 }
 func leafCertify(_ positions:[Vector2],triangles:[[Int]],uv:Bool)throws->Double {try certify(positions,triangles,uv:uv)}
 func leafCell(_ points:[Vector2])throws->[[Int]] {try cellTriangles(points.map{try Self.qpoint($0)})}
 func leafSample(_ uv:Vector2)throws->Sample {try sample(uv)}
 func leafDP(_ ring:[Int],arrays:[[Vector2]],initialCandidates:Int)throws->[[Int]] {
  var stats=Stats();stats.dpCandidates=initialCandidates;return try sharedDP(ring,arrays,&stats)
 }
#endif

}
#endif

#endif
