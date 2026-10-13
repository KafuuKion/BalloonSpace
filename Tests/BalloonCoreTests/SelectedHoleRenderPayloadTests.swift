import XCTest
@testable import BalloonCore

/// Synthetic transport tests, deliberately not geometry/owner/appearance certificates.
final class SelectedHoleRenderPayloadTests: XCTestCase {
    let boundary: [SIMD2<Float>] = [SIMD2(0,0), SIMD2(2,0), SIMD2(0,2),
                                   SIMD2(0.2,0.2), SIMD2(0.3,0.2), SIMD2(0.2,0.3)]
    func binding(revision: UInt64 = 7, root: String = "root") -> SelectedHoleRenderPayload.Binding {
        .init(balloonID: 23, shape: "donut", incarnation: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
              revision: revision, committedRoot: root, sourceIdentity: "source", atlasIdentity: "atlas",
              referenceIdentity: "reference", policyIdentity: "policy", materialIdentity: "material",
              geometryDigest: "geometry", attributeDigest: "attributes", readbackDigest: "readback")
    }
    func payload(extra: Bool = false, indices: [UInt32] = [0,1,2],
                 lambda: [Float]? = nil, positions: [SIMD2<Float>]? = nil) throws -> SelectedHoleRenderPayload {
        let p = positions ?? (boundary + (extra ? [SIMD2(0.5,0.5)] : []))
        return try .init(binding: binding(), physicalBoundary: boundary, loopSizes: [3,3],
                         worldFloat: p, uvFloat: p, indices: indices,
                         lambda: lambda ?? Array(repeating: 1.25, count: p.count),
                         regionShape: Array(repeating: -0.5, count: p.count),
                         boundaryDistance: [0,1,0,0,0,0] + (extra ? [0.5] : []))
    }
    func mesh(_ p: SelectedHoleRenderPayload, expected: SelectedHoleRenderPayload.Binding? = nil,
              physical: [SIMD2<Float>]? = nil) throws -> BalloonMeshBuffers {
        try p.meshBuffers(expected: expected ?? binding(), balloonID: 23, shape: "donut",
                          physicalBoundary: physical ?? boundary, loopSizes: [3,3], layer: .normal)
    }
    func testCopiesEveryVariableVertexAndIndex() throws {
        let p = try payload(extra: true, indices: [0,1,6,1,2,6])
        let m = try mesh(p)
        XCTAssertEqual(m.vertices.count, 7); XCTAssertEqual(m.indices, [0,1,6,1,2,6])
        for i in p.worldFloat.indices {
            XCTAssertEqual(m.vertices[i].position, p.worldFloat[i]); XCTAssertEqual(m.vertices[i].uv, p.uvFloat[i])
            XCTAssertEqual(m.vertices[i].lambda.bitPattern, p.lambda[i].bitPattern)
            XCTAssertEqual(m.vertices[i].regionShape.bitPattern, p.regionShape[i].bitPattern)
            XCTAssertEqual(m.vertices[i].boundaryDistance.bitPattern, p.boundaryDistance[i].bitPattern)
        }
    }
    func testNormalFormulaAndZeroFallback() throws {
        let m = try mesh(payload())
        for i in 0..<3 { XCTAssertEqual(m.vertices[i].inPlaneNormal, SIMD2(-1,0)) }
        for i in 3..<6 { XCTAssertEqual(m.vertices[i].inPlaneNormal, .zero) }
    }
    func testSameShapeIndependentTopologiesAndRepeatedFrames() throws {
        let a = try payload(), b = try payload(extra: true, indices: [0,1,6,1,2,6])
        XCTAssertNotEqual(a.transportDigest, b.transportDigest)
        XCTAssertEqual(try mesh(a), try mesh(a)); XCTAssertNotEqual(try mesh(a).indices, try mesh(b).indices)
        XCTAssertEqual(try mesh(a).vertices.count, 6)
    }
    func testRejectsStaleRevisionRootAndBoundaryBitChange() throws {
        let p = try payload()
        XCTAssertThrowsError(try mesh(p, expected: binding(revision: 8)))
        XCTAssertThrowsError(try mesh(p, expected: binding(root: "other")))
        var changed = boundary; changed[0].x = -Float.zero
        XCTAssertThrowsError(try mesh(p, physical: changed))
    }
    func testRejectsMismatchedAttributesAndMalformedIndices() throws {
        XCTAssertThrowsError(try payload(lambda: [1]))
        XCTAssertThrowsError(try payload(indices: [0,1]))
        XCTAssertThrowsError(try payload(indices: [0,1,99]))
        var positions = boundary; positions[4].x = .nan
        XCTAssertThrowsError(try payload(positions: positions))
    }
    func testCheckedByteCountsRejectOverflow() throws {
        XCTAssertEqual(try SelectedHoleRenderPayload.checkedBytes(count: 7, stride: 48), 336)
        XCTAssertThrowsError(try SelectedHoleRenderPayload.checkedBytes(count: Int.max, stride: 48))
        XCTAssertThrowsError(try SelectedHoleRenderPayload.checkedBytes(count: -1, stride: 48))
    }
    func testTransportDigestDeterministicAndInputValueCopy() throws {
        var input = boundary
        let p = try payload(positions: input)
        input[0].x = 42
        XCTAssertEqual(p.worldFloat[0].x, 0)
        XCTAssertEqual(p.transportDigest, try payload().transportDigest)
    }
}
