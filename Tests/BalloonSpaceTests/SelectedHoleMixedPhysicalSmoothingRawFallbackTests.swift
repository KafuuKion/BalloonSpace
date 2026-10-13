#if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT && BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
import Foundation
import CryptoKit
import XCTest
@testable import BalloonCore
@testable import BalloonSpace

/// Additive tests reuse the frozen r1 test's Input, fields(), input() and oracle().
/// Captures remain diagnostic inputs; fresh matching-source cycles are separate.
extension SelectedHolePhysicalSmoothingRawFallbackTests {
 func input127()throws->Input {
  let env=ProcessInfo.processInfo.environment
  guard let path=env["SELECTED_HOLE_CURRENT127_CAPTURE"],let resource=env["SELECTED_HOLE_CURRENT126_RESOURCE_DIR"] else {throw Failure.input}
  let data=try Data(contentsOf:URL(fileURLWithPath:path));guard data.count<=2*1024*1024 else {throw Failure.input}
  let cap=try JSONDecoder().decode(Capture.self,from:data)
  XCTAssertEqual(cap.sourceIdentity,"814ecc3d6a7b7f44d1cd77ee6e722c18d826b0f738160dcaba29c5410e4e123e")
  XCTAssertEqual(cap.captureKind,"current_returned_snapshot_adapter_input");XCTAssertEqual(cap.step,127)
  let vertices=try cap.verticesFloatBits.map { row -> BalloonMeshBuffers.Vertex in
   guard row.count==9 else {throw Failure.input};let f=row.map(Float.init(bitPattern:))
   var v=BalloonMeshBuffers.Vertex(position:SIMD2(f[0],f[1]),uv:SIMD2(f[2],f[3]),lambda:f[4],boundaryDistance:f[6],regionShape:f[5]);v.inPlaneNormal=SIMD2(f[7],f[8]);return v
  }
  let root=URL(fileURLWithPath:resource)
  let prepared=try PreparedApprovedHoleGeometry.prepare(indexData:Data(contentsOf:root.appendingPathComponent("accepted-index.json")),resourceData:Data(contentsOf:root.appendingPathComponent("donut.nc7geometry.json")),family:.donut)
  let atlas=try SelectedHoleRegisteredAtlas(prepared:prepared)
  let object=try XCTUnwrap(JSONSerialization.jsonObject(with:data) as? [String:Any])
  let lineage=try JSONDecoder().decode(A.Lineage.self,from:JSONSerialization.data(withJSONObject:try XCTUnwrap(object["lineage"]),options:[.sortedKeys]))
  XCTAssertEqual(lineage.schema,"ordered-geometric-actions/3")
  return Input(data:data,capture:cap,vertices:vertices,asset:atlas.asset,lineage:lineage)
 }
 func mixedRawOracle(_ input:[BalloonMeshBuffers.Vertex],_ output:A.Output)->String {
  var data=Data("selected-hole-final-visual/5-mixed-physical-smoothing-raw-r1|current-zero-replay|mixed-invalid-candidate-with-immutable-physical-face|unchanged-current-raw|world+UV-certified|NOT_VISUALLY_ACCEPTED".utf8)
  func word(_ u:UInt64) {for shift in stride(from:56,through:0,by:-8) {data.append(UInt8(truncatingIfNeeded:u>>shift))}}
  for array in [input,output.vertices] {word(UInt64(array.count));for v in array {for x in fields(v) {word(UInt64(x))}}}
  word(UInt64(output.indices.count));for x in output.indices {word(UInt64(x))}
  for loop in output.loops {word(UInt64(loop.count));for x in loop {word(UInt64(x))}}
  return SHA256.hash(data:data).map{String(format:"%02x",$0)}.joined()
 }
 func testCurrent127MixedCandidateUsesCertifiedRawOnlyWhenEnabled()throws {
  let i=try input127()
#if BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK && BALLOON_SELECTED_HOLE_MIXED_PHYSICAL_SMOOTHING_RAW_FALLBACK
  let out=try make(i),repeatOut=try make(i)
  XCTAssertTrue(out.repairWork.certifiedRawFallback);XCTAssertTrue(out.repairWork.mixedPhysicalRawFallback)
  XCTAssertEqual(out.vertices.count,i.vertices.count);XCTAssertEqual(out.indices,i.capture.indices)
  XCTAssertEqual(out.loops,i.asset.loops.map{Array($0.start..<($0.start+$0.count))})
  for (v,raw) in zip(out.vertices,i.vertices) {XCTAssertEqual(Array(fields(v).prefix(7)),Array(fields(raw).prefix(7)))}
  XCTAssertTrue(out.changedVisualInterior.isEmpty && out.linearEdges.isEmpty && out.repairWork.insertedVertices.isEmpty)
  XCTAssertEqual(out.repairWork.selectedFaces,0);XCTAssertEqual(out.repairWork.dpCandidates,0)
  XCTAssertEqual(out.repairWork.totalWork,i.capture.indices.count/3)
  let triangles=stride(from:0,to:out.indices.count,by:3).map{[Int(out.indices[$0]),Int(out.indices[$0+1]),Int(out.indices[$0+2])]}
  XCTAssertEqual(try SelectedHoleFinalVisualCertificate.check(points:out.vertices.map(\.position),triangles:triangles,loops:out.loops),out.worldCertificate)
  XCTAssertEqual(try SelectedHoleFinalVisualCertificate.check(points:out.vertices.map(\.uv),triangles:triangles,loops:out.loops),out.uvCertificate)
  XCTAssertEqual(out.worldCertificate.inputDigest,"dcf37cdb09b865923cfa3aaf32da10bd2cd33235e7a7f1711957f09ffbc35e6b")
  XCTAssertEqual(out.uvCertificate.inputDigest,"720b24d62ea12134da9340a143c5a3a012867d6862dce827f17cf7d038280bd1")
  XCTAssertTrue(out.worldCertificate.exactDyadicPositive && out.worldCertificate.exactPartition && out.uvCertificate.exactDyadicPositive && out.uvCertificate.exactPartition)
  XCTAssertTrue(out.vertices.allSatisfy{$0.inPlaneNormal.x.isFinite && $0.inPlaneNormal.y.isFinite})
  XCTAssertEqual(out.digest,mixedRawOracle(i.vertices,out));XCTAssertNotEqual(out.digest,oracle(i.vertices,out))
  XCTAssertEqual(out.digest,repeatOut.digest);XCTAssertEqual(out.vertices.map(fields),repeatOut.vertices.map(fields));XCTAssertEqual(out.indices,repeatOut.indices)
#else
  XCTAssertThrowsError(try make(i)){XCTAssertEqual($0 as? A.Failure,.noSharedTriangulation)}
#endif
 }
 func testCurrent126PreservesOriginalFallbackIdentity()throws {
  let i=try input()
#if BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK
  let out=try make(i)
  XCTAssertTrue(out.repairWork.certifiedRawFallback)
#if BALLOON_SELECTED_HOLE_MIXED_PHYSICAL_SMOOTHING_RAW_FALLBACK
  XCTAssertFalse(out.repairWork.mixedPhysicalRawFallback)
#endif
  XCTAssertEqual(out.digest,oracle(i.vertices,out))
  XCTAssertEqual(out.digest,"aadb5d79e32ff3858d36493354b191c8a5142fcb6ef90257d130d27ecf0f80ae")
  XCTAssertEqual(out.worldCertificate.inputDigest,"bf50c3ffe67f48e4a78a76a500f6a4afcb44b25fd1cc282f296a43ed69eb3953")
  XCTAssertEqual(out.uvCertificate.inputDigest,"5bff6e03c5407d87d52e9c287341422a31ca68b29c29cbcfe7ec78d30ff00e92")
#else
  XCTAssertThrowsError(try make(i)){XCTAssertEqual($0 as? A.Failure,.insertGeometry)}
#endif
 }
 func testInteriorOnlyRepairsRemainSmoothed()throws {
  guard let path=ProcessInfo.processInfo.environment["SELECTED_HOLE_FINAL_REPAIR_INPUT"] else {throw Failure.input}
  let root=URL(fileURLWithPath:path)
  let rows=try JSONDecoder().decode([SelectedHoleFinalVisualRepairTests.Input].self,from:Data(contentsOf:root.appendingPathComponent("inputs.json")))
  let controls=rows.filter{["treble121-v6","donut128-v6"].contains($0.id)}
  XCTAssertEqual(Set(controls.map(\.id)),Set(["treble121-v6","donut128-v6"]))
  func f(_ word:String)throws->Float {guard word.count==8,let bits=UInt32(word,radix:16) else {throw Failure.input};return Float(bitPattern:bits)}
  for row in controls {
   let vertices=try row.lambda.indices.map{i in BalloonMeshBuffers.Vertex(position:SIMD2(try f(row.positions[2*i]),try f(row.positions[2*i+1])),uv:SIMD2(try f(row.uv[2*i]),try f(row.uv[2*i+1])),lambda:try f(row.lambda[i]),boundaryDistance:try f(row.distance[i]),regionShape:try f(row.shape[i]))}
   let asset=try BalloonMeshAsset.load(Data(contentsOf:root.appendingPathComponent(row.family+".balloonmesh")))
   let lineage=try JSONDecoder().decode(A.Lineage.self,from:Data(contentsOf:root.appendingPathComponent(row.id+"-lineage.json")))
   let expected=try JSONDecoder().decode(SelectedHoleFinalVisualRepairTests.Expected.self,from:Data(contentsOf:root.appendingPathComponent(row.id+"-expected-final.json")))
   let out=try A().make(vertices:vertices,indices:row.indices,asset:asset,lineage:lineage)
#if BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK
   XCTAssertFalse(out.repairWork.certifiedRawFallback,row.id)
#if BALLOON_SELECTED_HOLE_MIXED_PHYSICAL_SMOOTHING_RAW_FALLBACK
   XCTAssertFalse(out.repairWork.mixedPhysicalRawFallback,row.id)
#endif
#endif
   XCTAssertFalse(out.repairWork.insertedVertices.isEmpty,row.id);XCTAssertFalse(out.changedVisualInterior.isEmpty,row.id)
   XCTAssertGreaterThan(out.vertices.count,vertices.count,row.id)
   let actual:[String:[UInt32]]=["position":out.vertices.flatMap{[$0.position.x.bitPattern,$0.position.y.bitPattern]},"uv":out.vertices.flatMap{[$0.uv.x.bitPattern,$0.uv.y.bitPattern]},"lambda":out.vertices.map{$0.lambda.bitPattern},"shape":out.vertices.map{$0.regionShape.bitPattern},"distance":out.vertices.map{$0.boundaryDistance.bitPattern},"normal":out.vertices.flatMap{[$0.inPlaneNormal.x.bitPattern,$0.inPlaneNormal.y.bitPattern]}]
   XCTAssertEqual(actual,expected.fields,row.id);XCTAssertEqual(out.indices,expected.triangles.flatMap{$0},row.id);XCTAssertEqual(out.loops,expected.loops,row.id)
   if row.id=="treble121-v6" {XCTAssertEqual(out.repairWork.selectedFaces,94);XCTAssertEqual(out.repairWork.dpCandidates,7784);XCTAssertEqual(out.repairWork.totalWork,88952)}
   if row.id=="donut128-v6" {XCTAssertEqual(out.repairWork.selectedFaces,17);XCTAssertEqual(out.repairWork.insertionChildEdgeExpansionRounds,2);XCTAssertEqual(out.repairWork.totalWork,37549)}
  }
 }
 func testMixedFallbackPreservesBudgetsAndUVCertificate()throws {
  let i=try input127()
  for bound in [0,i.capture.indices.count/3-1] {
   var policy=A.Policy();policy.maximumWork=bound
   XCTAssertThrowsError(try make(i,policy:policy)){XCTAssertEqual($0 as? A.Failure,.workBudget)}
  }
#if BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK && BALLOON_SELECTED_HOLE_MIXED_PHYSICAL_SMOOTHING_RAW_FALLBACK
  let triangles=stride(from:0,to:i.capture.indices.count,by:3).map{[Int(i.capture.indices[$0]),Int(i.capture.indices[$0+1]),Int(i.capture.indices[$0+2])]}
  let face=try XCTUnwrap(triangles.first{t in t.contains{$0>=i.asset.vertexCount}})
  let target=try XCTUnwrap(face.first{$0>=i.asset.vertexCount}),other=try XCTUnwrap(face.first{$0 != target})
  var vertices=i.vertices;vertices[target].uv=vertices[other].uv
  let object=try XCTUnwrap(JSONSerialization.jsonObject(with:i.data) as? [String:Any]);var lineageObject=try XCTUnwrap(object["lineage"] as? [String:Any])
  var uv=try XCTUnwrap(lineageObject["UVFloatBits"] as? [[String]])
  uv[target]=[vertices[target].uv.x,vertices[target].uv.y].map{String(format:"%016llx",Double($0).bitPattern)};lineageObject["UVFloatBits"]=uv
  let lineage=try JSONDecoder().decode(A.Lineage.self,from:JSONSerialization.data(withJSONObject:lineageObject,options:[.sortedKeys]))
  XCTAssertThrowsError(try A().make(vertices:vertices,indices:i.capture.indices,asset:i.asset,lineage:lineage,contacts:Set(i.capture.contacts))) {
   XCTAssertEqual($0 as? SelectedHoleFinalVisualCertificate.Failure,.nonpositiveFace)
  }
#endif
 }
}
#endif
