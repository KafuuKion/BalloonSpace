#if (BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation

/// EXPERIMENT ONLY. Construction slots remain immutable; this is final output indexing.
/// The caller must bind this value and construction actions to the geometry digest.
struct SelectedHoleGeneratedSlotProjection: Codable, Equatable {
 enum Failure:Error {case input,proof,topology,geometry,workBudget,campaignWorkBudget}
 struct Work:Equatable {
  let maximum=2_000_000
  private(set) var used=0,charges=[String:Int]()
#if HOLE_V5_LEAF
  static let gateMaximum=16_000_000
  private(set) static var gateUsed=0,gateCharges=[String:Int]()
#endif
  mutating func charge(_ category:String,_ amount:Int)throws {
   guard amount>=0,amount<=maximum-used else {throw Failure.workBudget}
#if HOLE_V5_LEAF
   guard amount<=Self.gateMaximum-Self.gateUsed else {throw Failure.campaignWorkBudget}
   Self.gateUsed += amount;Self.gateCharges[category,default:0] += amount
#endif
   used += amount;charges[category,default:0] += amount
  }
 }
 struct Retirement:Equatable {
  let actionIndex:Int,vertex:Int,steiner:Int
  let beforeTriangles:[[Int]],afterTriangles:[[Int]],star:[Int],ring:[Int]
  let minimums:[Double]
 }
 let originalCount:Int,physicalCount:Int,constructionCount:Int
 let outputToConstruction:[Int],constructionTriangles:[[Int]],retirements:[Retirement]
 private struct Edge:Hashable {let a:Int,b:Int;var reverse:Self {Self(a:b,b:a)};var key:Self {a<b ? self:reverse}}
 private static func edges(_ t:[Int])->[Edge] {t.indices.map{Edge(a:t[$0],b:t[($0+1)%t.count])}}
 private static func same(_ a:Vector2,_ b:Vector2)->Bool {a.x.bitPattern==b.x.bitPattern && a.y.bitPattern==b.y.bitPattern}
 private static func det(_ a:Vector2,_ b:Vector2,_ c:Vector2)->Double {(b.x-a.x)*(c.y-a.y)-(b.y-a.y)*(c.x-a.x)}
 func validateStructure(actionCount:Int,work:inout Work)throws {
  guard physicalCount>0,physicalCount<=originalCount,originalCount<=4096,
   constructionCount>=originalCount,constructionCount<=originalCount+384,
   actionCount>0,actionCount<=512,retirements.count==1,
   outputToConstruction.count>=originalCount,outputToConstruction.count<=constructionCount,
   !constructionTriangles.isEmpty,constructionTriangles.count<=8192 else {throw Failure.input}
  try work.charge("projectionStructure",constructionCount*32+constructionTriangles.count*16+retirements.count*16)
  guard outputToConstruction.allSatisfy({$0>=0 && $0<constructionCount}),
   outputToConstruction==Array(Set(outputToConstruction)).sorted(),
   Array(outputToConstruction.prefix(originalCount))==Array(0..<originalCount),
   !constructionTriangles.isEmpty,constructionTriangles.count<=8192,
   constructionTriangles.allSatisfy({$0.count==3 && Set($0).count==3 && $0.allSatisfy({$0>=0 && $0<constructionCount})}) else {throw Failure.input}
  let used=Set(constructionTriangles.flatMap{$0}),retired=retirements.map{$0.steiner},targets=retirements.map{$0.vertex},indices=retirements.map{$0.actionIndex}
  guard used==Set(outputToConstruction),Set(retired).count==retired.count,Set(targets).count==targets.count,
   Set(indices).count==indices.count,retired.allSatisfy({$0>=originalCount && $0<constructionCount}),
   targets.allSatisfy({$0>=physicalCount && $0<originalCount}),indices.allSatisfy({$0>=0 && $0<actionCount}),
   Set(retired)==Set(0..<constructionCount).subtracting(used) else {throw Failure.proof}
  let terminal=retirements[0],after=retirements[0].afterTriangles
  guard terminal.actionIndex==actionCount-1,!after.isEmpty,after.count<=constructionTriangles.count,
   Array(constructionTriangles.suffix(after.count))==after,terminal.star.count>0,terminal.star.count<=6,
   terminal.star.allSatisfy({$0>=0 && $0<after.count}),
   constructionTriangles.filter({$0.contains(terminal.vertex)})==terminal.star.map({after[$0]}) else {throw Failure.proof}

 }
 func project<T>(_ values:[T],work:inout Work)throws->[T] {
  guard constructionCount>=0,constructionCount<=4480,values.count==constructionCount,outputToConstruction.count<=constructionCount else {throw Failure.input}
  try work.charge("projectValues",outputToConstruction.count*2)
  guard outputToConstruction.allSatisfy({$0>=0 && $0<values.count}) else {throw Failure.input}
  return outputToConstruction.map{values[$0]}
 }
 func outputTriangles(work:inout Work)throws->[[Int]] {
  guard outputToConstruction.count<=4480,constructionTriangles.count<=8192 else {throw Failure.input}
  try work.charge("projectTriangles",outputToConstruction.count*4+constructionTriangles.count*8)
  guard Set(outputToConstruction).count==outputToConstruction.count,constructionTriangles.allSatisfy({$0.count==3}) else {throw Failure.input}
  let inverse=Dictionary(uniqueKeysWithValues:outputToConstruction.enumerated().map{($0.element,$0.offset)})
  return try constructionTriangles.map{t in try t.map{v in guard let result=inverse[v] else {throw Failure.topology};return result}}
 }
 /// Called at the retirement's action before any later construction actions execute.
 /// world/floatWorld already contain this action's correctly replayed replacement value.
 func validateRetirement(_ r:Retirement,world:[Vector2],floatWorld:[Vector2],uv:[Vector2],floatUV:[Vector2],parents:[Int],weights:[BoundedRational],floatParents:[Int],floatWeights:[BoundedRational],work:inout Work)throws {
  let arrays=[world,floatWorld,uv,floatUV],v=r.vertex,s=r.steiner
  guard v>=0,v<world.count,v>=physicalCount,v<originalCount,s>=0,s>=originalCount,s<world.count,
   arrays.allSatisfy({$0.count>=world.count}),world.count<=constructionCount,
   !r.beforeTriangles.isEmpty,r.beforeTriangles.count<=1536,r.afterTriangles.count==r.beforeTriangles.count,
   r.ring.count>=3,r.ring.count<=6,r.star.count<=6,world.count<=4480 else {throw Failure.proof}
  try work.charge("retirementReplay",world.count*8+r.beforeTriangles.count*48+12*256)
  guard r.ring.allSatisfy({$0>=0 && $0<world.count}),r.beforeTriangles.allSatisfy({$0.count==3 && Set($0).count==3 && $0.allSatisfy({$0>=0 && $0<world.count})}),
   !r.beforeTriangles.contains(where:{$0.contains(v)}),Self.same(floatUV[v],floatUV[s]) else {throw Failure.proof}
  let used=Set(r.beforeTriangles.flatMap{$0}),aliases=used.filter{$0 != v && Self.same(floatUV[$0],floatUV[v])}
  guard aliases==Set([s]) else {throw Failure.proof}
  let star=r.beforeTriangles.indices.filter{r.beforeTriangles[$0].contains(s)}
  guard star==r.star,!star.isEmpty,star.count<=6,r.ring.count>=3,r.ring.count<=6,
   Set(r.ring).count==r.ring.count,!r.ring.contains(v),!r.ring.contains(s),
   Set(star.flatMap{r.beforeTriangles[$0]})==Set(r.ring).union([s]) else {throw Failure.proof}
  var doubleHits=Set<Int>(),floatHits=Set<Int>(),firstDouble=[Int](),firstFloat=[Int]()
  for (i,t) in r.beforeTriangles.enumerated() {
   for (rep,ps) in [uv,floatUV].enumerated() {
    let signs=try Self.edges(t).map{try HoleV2Dyadic.sign(ps[$0.a],ps[$0.b],ps[v])}
    if signs.min()!>=0 {if rep==0 {doubleHits.insert(i);if firstDouble.isEmpty {firstDouble=t}} else {floatHits.insert(i);if firstFloat.isEmpty {firstFloat=t}}}
   }
  }
  guard !doubleHits.isEmpty,doubleHits.isSubset(of:Set(star)),floatHits==Set(star),doubleHits.count>2 || floatHits.count>2,
   r.afterTriangles==r.beforeTriangles.map({$0.map{$0==s ? v:$0}}) else {throw Failure.proof}
  func exactDet(_ a:Vector2,_ b:Vector2,_ c:Vector2)throws->BoundedRational {
   typealias Q=BoundedRational
   let x1=try Q(exactly:b.x).subtracting(Q(exactly:a.x)),y1=try Q(exactly:b.y).subtracting(Q(exactly:a.y))
   let x2=try Q(exactly:c.x).subtracting(Q(exactly:a.x)),y2=try Q(exactly:c.y).subtracting(Q(exactly:a.y))
   return try x1.multiplied(by:y2).subtracting(y1.multiplied(by:x2))
  }
  func exactWeights(_ ps:[Vector2],_ t:[Int])throws->[BoundedRational] {
   let a=ps[t[0]],b=ps[t[1]],c=ps[t[2]],p=ps[v],den=try exactDet(a,b,c)
   guard den.sign>0 else {throw Failure.geometry}
   return [try exactDet(p,b,c).divided(by:den),try exactDet(a,p,c).divided(by:den),try exactDet(a,b,p).divided(by:den)]
  }
  guard parents==firstDouble,floatParents==firstFloat,
   weights == (try exactWeights(uv,firstDouble)),floatWeights == (try exactWeights(floatUV,firstFloat)) else {throw Failure.proof}
  let children=star.map{r.afterTriangles[$0]},boundary=Set(Self.edges(r.ring))
  var incidence=[Edge:[Edge]](),childUsed=Set<Int>()
  for t in children {childUsed.formUnion(t);for e in Self.edges(t) {incidence[e.key,default:[]].append(e)}}
  var exposed=Set<Edge>()
  for es in incidence.values {if es.count==1 {exposed.insert(es[0])} else {guard es.count==2,es[0]==es[1].reverse else {throw Failure.topology}}}
  guard exposed==boundary,childUsed.count-incidence.count+children.count==1 else {throw Failure.topology}
  // The terminal region is anchored to final topology. Certify the inverse/old alias star too.
  let oldChildren=star.map{r.beforeTriangles[$0]}
  for ps in arrays {for t in oldChildren {
   guard Self.det(ps[t[0]],ps[t[1]],ps[t[2]])>PreparedApprovedHoleGeometry.areaTolerance,
    try HoleV2Dyadic.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)>0 else {throw Failure.geometry}
  }}
  var minima=[Double]()
  for ps in arrays {
   let domain=try OrientedBoundaryDomain(outer:r.ring,holes:[])
   try domain.validate(in:ps,lengthTolerance:PreparedApprovedHoleGeometry.lengthTolerance,areaTolerance:PreparedApprovedHoleGeometry.areaTolerance)
   var minimum=Double.infinity
   for t in children {
    let value=Self.det(ps[t[0]],ps[t[1]],ps[t[2]])
    guard value.isFinite,value>PreparedApprovedHoleGeometry.areaTolerance,
     try HoleV2Dyadic.sign(ps[t[0]],ps[t[1]],ps[t[2]],minus:PreparedApprovedHoleGeometry.areaTolerance)>0 else {throw Failure.geometry}
    minimum=min(minimum,value)
   };minima.append(minimum)
  }
  guard minima==r.minimums else {throw Failure.geometry}
 }
}

// Schema4-only wire: every floating value is an exact bit word, never decimal JSON.
extension SelectedHoleGeneratedSlotProjection.Retirement:Codable {
 enum CodingKeys:String,CodingKey {case actionIndex,vertex,steiner,beforeTriangles,afterTriangles,star,ring,minimumBits}
 init(from decoder:Decoder)throws {
  let c=try decoder.container(keyedBy:CodingKeys.self)
  let words=try c.decode([String].self,forKey:.minimumBits)
  guard words.count==4 else {throw SelectedHoleGeneratedSlotProjection.Failure.input}
  let values=try words.map {word -> Double in
   guard word.count==16,let bits=UInt64(word,radix:16),String(format:"%016llx",bits)==word,Double(bitPattern:bits).isFinite else {throw SelectedHoleGeneratedSlotProjection.Failure.input}
   return Double(bitPattern:bits)
  }
  self.init(actionIndex:try c.decode(Int.self,forKey:.actionIndex),vertex:try c.decode(Int.self,forKey:.vertex),steiner:try c.decode(Int.self,forKey:.steiner),beforeTriangles:try c.decode([[Int]].self,forKey:.beforeTriangles),afterTriangles:try c.decode([[Int]].self,forKey:.afterTriangles),star:try c.decode([Int].self,forKey:.star),ring:try c.decode([Int].self,forKey:.ring),minimums:values)
 }
 func encode(to encoder:Encoder)throws {
  var c=encoder.container(keyedBy:CodingKeys.self)
  try c.encode(actionIndex,forKey:.actionIndex);try c.encode(vertex,forKey:.vertex);try c.encode(steiner,forKey:.steiner)
  try c.encode(beforeTriangles,forKey:.beforeTriangles);try c.encode(afterTriangles,forKey:.afterTriangles)
  try c.encode(star,forKey:.star);try c.encode(ring,forKey:.ring)
  try c.encode(minimums.map{String(format:"%016llx",$0.bitPattern)},forKey:.minimumBits)
 }
}
#endif
