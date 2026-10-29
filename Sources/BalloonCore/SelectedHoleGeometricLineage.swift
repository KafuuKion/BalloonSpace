#if (BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE && BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT) || BALLOON_DONUT_PRODUCT_PREPARATION
import Foundation
import CryptoKit

/// Readonly successful-construction lineage. Rendering transport requires its own final certificate.
/// Wire schema3 uses exact canonical words; schema2 decimal strings remain model fixtures only.
struct SelectedHoleGeometricLineage {
 enum Failure:Error {case missingParents,inconsistentParents,inconsistentCounts}
 enum Kind:String {case overlayExactDoubleAndActualFloat,reinsertOrderedDoubleAndExactAuthoritativeFloat}
 struct Action {
  let targetVertex:Int,targetVersion:Int,kind:Kind
  let parents:[Int],parentVersions:[Int],weights:[BoundedRational],weightsDouble:[Double]
  let floatParents:[Int],floatParentVersions:[Int],floatWeights:[BoundedRational]
  let worldDouble:Vector2,worldFloat:Vector2
 }
 let geometryDigest:String,physicalCount:Int,originalRenderCount:Int
 let initialWorld:[Vector2],initialWorldFloat:[Vector2],actions:[Action],finalVersions:[Int]
 let finalWorld:[Vector2],finalWorldFloat:[Vector2],uvFloat:[Vector2],triangles:[[Int]]
 let outputProjection:SelectedHoleGeneratedSlotProjection?
 let constructionUV:[Vector2]?
 init(geometryDigest:String,physicalCount:Int,originalRenderCount:Int,initialWorld:[Vector2],initialWorldFloat:[Vector2],actions:[Action],finalVersions:[Int],finalWorld:[Vector2],finalWorldFloat:[Vector2],uvFloat:[Vector2],triangles:[[Int]],outputProjection:SelectedHoleGeneratedSlotProjection?=nil,constructionUV:[Vector2]?=nil) {
  self.geometryDigest=geometryDigest;self.physicalCount=physicalCount;self.originalRenderCount=originalRenderCount
  self.initialWorld=initialWorld;self.initialWorldFloat=initialWorldFloat;self.actions=actions;self.finalVersions=finalVersions
  self.finalWorld=finalWorld;self.finalWorldFloat=finalWorldFloat;self.uvFloat=uvFloat;self.triangles=triangles;self.outputProjection=outputProjection;self.constructionUV=constructionUV
 }

 private static func bits(_ ps:[Vector2])->[[String]] {
  ps.map{[String(format:"%016llx",$0.x.bitPattern),String(format:"%016llx",$0.y.bitPattern)]}
 }
 private static func exact(_ weights:[BoundedRational])->[[String:Any]] {
  weights.map {q in let w=q.canonicalWords;return ["sign":w.sign,"numeratorWords":w.numeratorWords,"denominatorWords":w.denominatorWords]}
 }
 /// Encoding is explicit/on demand, so intermediate admission checks do not serialize a trace.
 func encodedActions(workReport:((SelectedHoleGeneratedSlotProjection.Work)->Void)?=nil)throws->Data {
  let records:[[String:Any]]=actions.map {a in
   ["targetVertex":a.targetVertex,"targetVersion":a.targetVersion,"kind":a.kind.rawValue,
    "parents":a.parents,"parentVersions":a.parentVersions,"weightsExactWords":Self.exact(a.weights),
    "weightsDoubleBits":a.weightsDouble.map{String(format:"%016llx",$0.bitPattern)},
    "floatParents":a.floatParents,"floatParentVersions":a.floatParentVersions,"floatWeightsExactWords":Self.exact(a.floatWeights),
    "worldDoubleBits":Self.bits([a.worldDouble])[0],"worldFloatBits":Self.bits([a.worldFloat])[0]]
  }
  var object:[String:Any]=["schema":"ordered-geometric-actions/3","geometryDigest":geometryDigest,
   "physicalCount":physicalCount,"originalRenderCount":originalRenderCount,
   "initialVersions":Array(repeating:0,count:originalRenderCount),"parentsAreMeshVertexIDs":true,
   "initialWorldDoubleBits":Self.bits(initialWorld),"initialWorldFloatBits":Self.bits(initialWorldFloat),
   "actions":records,"finalVersions":finalVersions,
   "finalWorldDoubleBits":Self.bits(finalWorld),"finalWorldFloatBits":Self.bits(finalWorldFloat),
   "UVFloatBits":Self.bits(uvFloat),"triangles":triangles]
  if let projection=outputProjection {
#if !BALLOON_SELECTED_HOLE_GENERATED_SLOT_PROJECTION_EXPERIMENT && !BALLOON_DONUT_PRODUCT_PREPARATION
   throw Failure.inconsistentCounts
#else
   var projectionWork=SelectedHoleGeneratedSlotProjection.Work()
   try projection.validateStructure(actionCount:actions.count,work:&projectionWork)
   guard let constructionUV=constructionUV,constructionUV.count==finalWorld.count else {throw Failure.inconsistentCounts}
   object["constructionUVBits"]=Self.bits(constructionUV)
   guard projection.originalCount==originalRenderCount,projection.physicalCount==physicalCount,
    projection.constructionCount==finalWorld.count,finalWorld.count==finalWorldFloat.count,
    finalVersions.count==finalWorld.count,uvFloat.count==finalWorld.count,projection.constructionTriangles==triangles else {throw Failure.inconsistentCounts}
   object["schema"]="ordered-geometric-actions/4-generated-slot-projection-experiment"
   object["parentsAreMeshVertexIDs"]=false;object["parentsAreConstructionSlotIDs"]=true
   object["outputProjection"]=try JSONSerialization.jsonObject(with:JSONEncoder().encode(projection))
   object["constructionWorldDoubleBits"]=Self.bits(finalWorld);object["constructionWorldFloatBits"]=Self.bits(finalWorldFloat)
   object["constructionUVFloatBits"]=Self.bits(uvFloat)
   object["finalWorldDoubleBits"]=Self.bits(try projection.project(finalWorld,work:&projectionWork))
   object["finalWorldFloatBits"]=Self.bits(try projection.project(finalWorldFloat,work:&projectionWork))
   object["UVFloatBits"]=Self.bits(try projection.project(uvFloat,work:&projectionWork));object["triangles"]=try projection.outputTriangles(work:&projectionWork)
   workReport?(projectionWork)
#endif
  }
  if outputProjection != nil {return try JSONSerialization.data(withJSONObject:object,options:[.sortedKeys,.withoutEscapingSlashes])}
  return try JSONSerialization.data(withJSONObject:object,options:[.sortedKeys])
 }
 func encodedDigest(workReport:((SelectedHoleGeneratedSlotProjection.Work)->Void)?=nil)throws->String {SHA256.hash(data:try encodedActions(workReport:workReport)).map{String(format:"%02x",$0)}.joined()}
}
#else
#if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT
import Foundation
import CryptoKit

/// Readonly successful-construction lineage. Rendering transport requires its own final certificate.
/// Wire schema3 uses exact canonical words; schema2 decimal strings remain model fixtures only.
struct SelectedHoleGeometricLineage {
 enum Failure:Error {case missingParents,inconsistentParents,inconsistentCounts}
 enum Kind:String {case overlayExactDoubleAndActualFloat,reinsertOrderedDoubleAndExactAuthoritativeFloat}
 struct Action {
  let targetVertex:Int,targetVersion:Int,kind:Kind
  let parents:[Int],parentVersions:[Int],weights:[BoundedRational],weightsDouble:[Double]
  let floatParents:[Int],floatParentVersions:[Int],floatWeights:[BoundedRational]
  let worldDouble:Vector2,worldFloat:Vector2
 }
 let geometryDigest:String,physicalCount:Int,originalRenderCount:Int
 let initialWorld:[Vector2],initialWorldFloat:[Vector2],actions:[Action],finalVersions:[Int]
 let finalWorld:[Vector2],finalWorldFloat:[Vector2],uvFloat:[Vector2],triangles:[[Int]]
 private static func bits(_ ps:[Vector2])->[[String]] {
  ps.map{[String(format:"%016llx",$0.x.bitPattern),String(format:"%016llx",$0.y.bitPattern)]}
 }
 private static func exact(_ weights:[BoundedRational])->[[String:Any]] {
  weights.map {q in let w=q.canonicalWords;return ["sign":w.sign,"numeratorWords":w.numeratorWords,"denominatorWords":w.denominatorWords]}
 }
 /// Encoding is explicit/on demand, so intermediate admission checks do not serialize a trace.
 func encodedActions()throws->Data {
  let records:[[String:Any]]=actions.map {a in
   ["targetVertex":a.targetVertex,"targetVersion":a.targetVersion,"kind":a.kind.rawValue,
    "parents":a.parents,"parentVersions":a.parentVersions,"weightsExactWords":Self.exact(a.weights),
    "weightsDoubleBits":a.weightsDouble.map{String(format:"%016llx",$0.bitPattern)},
    "floatParents":a.floatParents,"floatParentVersions":a.floatParentVersions,"floatWeightsExactWords":Self.exact(a.floatWeights),
    "worldDoubleBits":Self.bits([a.worldDouble])[0],"worldFloatBits":Self.bits([a.worldFloat])[0]]
  }
  let object:[String:Any]=["schema":"ordered-geometric-actions/3","geometryDigest":geometryDigest,
   "physicalCount":physicalCount,"originalRenderCount":originalRenderCount,
   "initialVersions":Array(repeating:0,count:originalRenderCount),"parentsAreMeshVertexIDs":true,
   "initialWorldDoubleBits":Self.bits(initialWorld),"initialWorldFloatBits":Self.bits(initialWorldFloat),
   "actions":records,"finalVersions":finalVersions,
   "finalWorldDoubleBits":Self.bits(finalWorld),"finalWorldFloatBits":Self.bits(finalWorldFloat),
   "UVFloatBits":Self.bits(uvFloat),"triangles":triangles]
  return try JSONSerialization.data(withJSONObject:object,options:[.sortedKeys])
 }
 func encodedDigest()throws->String {SHA256.hash(data:try encodedActions()).map{String(format:"%02x",$0)}.joined()}
}

#else

#endif
#endif
