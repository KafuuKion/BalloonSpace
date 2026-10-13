#if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT && BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
import Foundation
import CryptoKit
import XCTest
@testable import BalloonCore
@testable import BalloonSpace

/// Authentic captured adapter input only. This is not fresh matching-source World,
/// full App, Metal, or visual acceptance evidence.
final class SelectedHolePhysicalSmoothingRawFallbackTests: XCTestCase {
 typealias A=SelectedHoleFinalVisualAdapter
 enum Failure:Error {case input}
 struct Capture:Decodable {
  let sourceIdentity:String,captureKind:String,step:Int,generation:UInt64
  let verticesFloatBits:[[UInt32]],indices:[UInt32],contacts:[Int]
 }
 struct Input {
  let data:Data,capture:Capture,vertices:[BalloonMeshBuffers.Vertex],asset:BalloonMeshAsset,lineage:A.Lineage
 }
 func input()throws->Input {
  let env=ProcessInfo.processInfo.environment
  guard let path=env["SELECTED_HOLE_CURRENT126_CAPTURE"],let resource=env["SELECTED_HOLE_CURRENT126_RESOURCE_DIR"] else {throw Failure.input}
  let data=try Data(contentsOf:URL(fileURLWithPath:path))
  guard data.count<=2*1024*1024 else {throw Failure.input}
  let cap=try JSONDecoder().decode(Capture.self,from:data)
  XCTAssertEqual(cap.sourceIdentity,"ab906a248634beba6b5c9030f00117a3e3987fcb03754f9087620594abeb26dd")
  XCTAssertEqual(cap.captureKind,"current_returned_snapshot_adapter_input");XCTAssertEqual(cap.step,126)
  let vertices=try cap.verticesFloatBits.map { row -> BalloonMeshBuffers.Vertex in
   guard row.count==9 else {throw Failure.input}
   let f=row.map(Float.init(bitPattern:));var v=BalloonMeshBuffers.Vertex(position:SIMD2(f[0],f[1]),uv:SIMD2(f[2],f[3]),lambda:f[4],boundaryDistance:f[6],regionShape:f[5])
   v.inPlaneNormal=SIMD2(f[7],f[8]);return v
  }
  let root=URL(fileURLWithPath:resource)
  let prepared=try PreparedApprovedHoleGeometry.prepare(indexData:Data(contentsOf:root.appendingPathComponent("accepted-index.json")),resourceData:Data(contentsOf:root.appendingPathComponent("donut.nc7geometry.json")),family:.donut)
  let atlas=try SelectedHoleRegisteredAtlas(prepared:prepared)
  let object=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
  let lineage=try JSONDecoder().decode(A.Lineage.self,from:JSONSerialization.data(withJSONObject:try XCTUnwrap(object["lineage"]),options:[.sortedKeys]))
  return Input(data:data,capture:cap,vertices:vertices,asset:atlas.asset,lineage:lineage)
 }
 func make(_ input:Input,policy:A.Policy=A.Policy())throws->A.Output {
  try A(policy:policy).make(vertices:input.vertices,indices:input.capture.indices,asset:input.asset,lineage:input.lineage,contacts:Set(input.capture.contacts))
 }
 func fields(_ v:BalloonMeshBuffers.Vertex)->[UInt32] {
  [v.position.x,v.position.y,v.uv.x,v.uv.y,v.lambda,v.regionShape,v.boundaryDistance,v.inPlaneNormal.x,v.inPlaneNormal.y].map(\.bitPattern)
 }
 func oracle(_ input:[BalloonMeshBuffers.Vertex],_ output:A.Output)->String {
  // Independent frozen policy text and byte encoding; never invoke adapter digest code.
  var data=Data("selected-hole-final-visual/4-physical-smoothing-raw-r1|current-zero-replay|physical-only-invalid-candidate|unchanged-current-raw|world+UV-certified|NOT_VISUALLY_ACCEPTED".utf8)
  func word(_ u:UInt64) {for shift in stride(from:56,through:0,by:-8) {data.append(UInt8(truncatingIfNeeded:u>>shift))}}
  for array in [input,output.vertices] {word(UInt64(array.count));for v in array {for x in fields(v) {word(UInt64(x))}}}
  word(UInt64(output.indices.count));for i in output.indices {word(UInt64(i))}
  for loop in output.loops {word(UInt64(loop.count));for i in loop {word(UInt64(i))}}
  return SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
 }
 func testCaptured126RawIsCertifiedOrBaselineRefuses()throws {
  let i=try input()
#if BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK
  let output=try make(i),repeated=try make(i)
  XCTAssertTrue(output.repairWork.certifiedRawFallback)
  XCTAssertEqual(output.indices,i.capture.indices)
  XCTAssertEqual(output.vertices.count,i.vertices.count)
  XCTAssertEqual(output.loops,i.asset.loops.map{Array($0.start..<($0.start+$0.count))})
  XCTAssertTrue(output.changedVisualInterior.isEmpty);XCTAssertTrue(output.linearEdges.isEmpty)
  XCTAssertTrue(output.repairWork.insertedVertices.isEmpty);XCTAssertEqual(output.repairWork.selectedFaces,0)
  XCTAssertEqual(output.repairWork.totalWork,i.capture.indices.count/3)
  for (actual,raw) in zip(output.vertices,i.vertices) {XCTAssertEqual(Array(fields(actual).prefix(7)),Array(fields(raw).prefix(7)))}
  let triangles=stride(from:0,to:output.indices.count,by:3).map{[Int(output.indices[$0]),Int(output.indices[$0+1]),Int(output.indices[$0+2])]}
  XCTAssertEqual(try SelectedHoleFinalVisualCertificate.check(points:output.vertices.map(\.position),triangles:triangles,loops:output.loops),output.worldCertificate)
  XCTAssertEqual(try SelectedHoleFinalVisualCertificate.check(points:output.vertices.map(\.uv),triangles:triangles,loops:output.loops),output.uvCertificate)
  XCTAssertTrue(output.worldCertificate.exactDyadicPositive && output.worldCertificate.exactPartition)
  XCTAssertTrue(output.uvCertificate.exactDyadicPositive && output.uvCertificate.exactPartition)
  XCTAssertTrue(output.vertices.allSatisfy{$0.inPlaneNormal.x.isFinite && $0.inPlaneNormal.y.isFinite})
  XCTAssertEqual(output.digest,oracle(i.vertices,output))
  XCTAssertEqual(output.digest,repeated.digest);XCTAssertEqual(output.vertices.map(fields),repeated.vertices.map(fields))
  XCTAssertEqual(output.indices,repeated.indices);XCTAssertEqual(output.loops,repeated.loops)
#else
  XCTAssertThrowsError(try make(i)){XCTAssertEqual($0 as? A.Failure,.insertGeometry)}
#endif
 }
 func testBudgetAndBindingRefusalsRemainClosed()throws {
  let i=try input();var policy=A.Policy();policy.maximumWork=0
  XCTAssertThrowsError(try make(i,policy:policy)){XCTAssertEqual($0 as? A.Failure,.workBudget)}
  var changed=i.vertices;changed[0].position.x=changed[0].position.x.nextUp
  XCTAssertThrowsError(try A().make(vertices:changed,indices:i.capture.indices,asset:i.asset,lineage:i.lineage)){XCTAssertEqual($0 as? A.Failure,.binding)}
  changed=i.vertices;changed[0].uv.x=changed[0].uv.x.nextUp
  XCTAssertThrowsError(try A().make(vertices:changed,indices:i.capture.indices,asset:i.asset,lineage:i.lineage)){XCTAssertEqual($0 as? A.Failure,.binding)}
  var indices=i.capture.indices;indices.swapAt(0,1)
  XCTAssertThrowsError(try A().make(vertices:i.vertices,indices:indices,asset:i.asset,lineage:i.lineage)){XCTAssertEqual($0 as? A.Failure,.binding)}
  XCTAssertThrowsError(try A().make(vertices:i.vertices,indices:i.capture.indices,asset:i.asset,lineage:i.lineage,contacts:[i.asset.vertexCount])) {XCTAssertTrue($0 is SelectedHoleVisualBoundaryPrototype.Failure)}
  var object=try XCTUnwrap(JSONSerialization.jsonObject(with:i.data) as? [String:Any])
  var lineage=try XCTUnwrap(object["lineage"] as? [String:Any]);lineage["schema"]="invalid-schema";object["lineage"]=lineage
  let invalid=try JSONDecoder().decode(A.Lineage.self,from:JSONSerialization.data(withJSONObject:lineage,options:[.sortedKeys]))
  XCTAssertThrowsError(try A().make(vertices:i.vertices,indices:i.capture.indices,asset:i.asset,lineage:invalid)){XCTAssertEqual($0 as? A.Failure,.input)}
 }
 func testRawWorldAndUVValidatorsStillRejectDegenerateInput()throws {
  let i=try input(),indices=i.capture.indices
  let triangles=stride(from:0,to:indices.count,by:3).map{[Int(indices[$0]),Int(indices[$0+1]),Int(indices[$0+2])]}
  let loops=i.asset.loops.map{Array($0.start..<($0.start+$0.count))}
  for original in [i.vertices.map(\.position),i.vertices.map(\.uv)] {
   _=try SelectedHoleFinalVisualCertificate.check(points:original,triangles:triangles,loops:loops)
   var corrupt=original;corrupt[Int(indices[0])]=corrupt[Int(indices[1])]
   XCTAssertThrowsError(try SelectedHoleFinalVisualCertificate.check(points:corrupt,triangles:triangles,loops:loops)) {XCTAssertTrue($0 is SelectedHoleFinalVisualCertificate.Failure)}
  }
 }
}
#endif
