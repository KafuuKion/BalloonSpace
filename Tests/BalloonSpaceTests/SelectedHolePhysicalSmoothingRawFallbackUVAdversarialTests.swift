#if BALLOON_SELECTED_HOLE_FINAL_CONSUMER_EXPERIMENT && BALLOON_SELECTED_HOLE_WORLD_CYCLE_FIXTURE
import Foundation
import XCTest
@testable import BalloonCore
@testable import BalloonSpace

extension SelectedHolePhysicalSmoothingRawFallbackTests {
 /// Direct adapter adversary: mutate UV and its local lineage binding together.
 /// This does not constitute an authenticated World/material carrier mutation.
 /// Schema3 world replay does not depend on these UVFloatBits, so the same
 /// physical-only invalid smoothed candidate reaches the exact fallback marker.
 func testMatchedUVCorruptionStillFailsFinalCertificate()throws {
  let i=try input()
  XCTAssertEqual(i.lineage.schema,"ordered-geometric-actions/3")
  let triangles=stride(from:0,to:i.capture.indices.count,by:3).map{[Int(i.capture.indices[$0]),Int(i.capture.indices[$0+1]),Int(i.capture.indices[$0+2])]}
  let loops=i.asset.loops.map{Array($0.start..<($0.start+$0.count))}
  let face=try XCTUnwrap(triangles.first{t in t.contains{$0>=i.asset.vertexCount}})
  let target=try XCTUnwrap(face.first{$0>=i.asset.vertexCount})
  let other=try XCTUnwrap(face.first{$0 != target})
  var vertices=i.vertices
  vertices[target].uv=vertices[other].uv
  // Only an interior UV changes; actual world bits and both boundary loops do not.
  for (actual,original) in zip(vertices,i.vertices) {
   XCTAssertEqual(actual.position.x.bitPattern,original.position.x.bitPattern)
   XCTAssertEqual(actual.position.y.bitPattern,original.position.y.bitPattern)
  }
  for v in loops.flatMap({$0}) {
   XCTAssertEqual(vertices[v].uv.x.bitPattern,i.vertices[v].uv.x.bitPattern)
   XCTAssertEqual(vertices[v].uv.y.bitPattern,i.vertices[v].uv.y.bitPattern)
  }
  _=try SelectedHoleFinalVisualCertificate.check(points:vertices.map(\.position),triangles:triangles,loops:loops)
  XCTAssertThrowsError(try SelectedHoleFinalVisualCertificate.check(points:vertices.map(\.uv),triangles:triangles,loops:loops)) {
   XCTAssertEqual($0 as? SelectedHoleFinalVisualCertificate.Failure,.nonpositiveFace)
  }
  let object=try XCTUnwrap(JSONSerialization.jsonObject(with:i.data) as? [String:Any])
  var lineageObject=try XCTUnwrap(object["lineage"] as? [String:Any])
  var uvWords=try XCTUnwrap(lineageObject["UVFloatBits"] as? [[String]])
  uvWords[target]=[vertices[target].uv.x,vertices[target].uv.y].map{String(format:"%016llx",Double($0).bitPattern)}
  lineageObject["UVFloatBits"]=uvWords
  let lineage=try JSONDecoder().decode(A.Lineage.self,from:JSONSerialization.data(withJSONObject:lineageObject,options:[.sortedKeys]))
  XCTAssertThrowsError(try A().make(vertices:vertices,indices:i.capture.indices,asset:i.asset,lineage:lineage,contacts:Set(i.capture.contacts))) {
#if BALLOON_SELECTED_HOLE_PHYSICAL_SMOOTHING_RAW_FALLBACK
   XCTAssertEqual($0 as? SelectedHoleFinalVisualCertificate.Failure,.nonpositiveFace)
#else
   XCTAssertEqual($0 as? A.Failure,.insertGeometry)
#endif
  }
 }
}
#endif
