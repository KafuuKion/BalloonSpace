import XCTest
import Metal
@testable import BalloonCore
@testable import BalloonSpace

final class SelectedHoleRenderUploadTests: XCTestCase {
    func fixture(extra: Bool) throws -> (BalloonSnapshot, SelectedHoleRenderPayload.Binding) {
        let physical: [SIMD2<Float>] = [SIMD2(0,0),SIMD2(2,0),SIMD2(0,2),SIMD2(0.2,0.2),SIMD2(0.3,0.2),SIMD2(0.2,0.3)]
        let world = physical + (extra ? [SIMD2(0.5,0.5)] : [])
        let binding = SelectedHoleRenderPayload.Binding(balloonID: 23, shape: "donut", incarnation: UUID(),
            revision: extra ? 8 : 7, committedRoot: "root", sourceIdentity: "source", atlasIdentity: "atlas",
            referenceIdentity: "reference", policyIdentity: "synthetic-test-only", materialIdentity: "material",
            geometryDigest: "geometry", attributeDigest: "attribute", readbackDigest: "readback")
        let payload = try SelectedHoleRenderPayload(binding: binding, physicalBoundary: physical,
            loopSizes: [3,3], worldFloat: world, uvFloat: world,
            indices: extra ? [0,1,6,1,2,6] : [0,1,2], lambda: Array(repeating: 1, count: world.count),
            regionShape: Array(repeating: 0, count: world.count), boundaryDistance: Array(repeating: 0, count: world.count))
        var snapshot = BalloonSnapshot(id: 23, shape: .donut, color: .ice, layer: .normal,
            vertices: physical, loopSizes: [3,3], lambdaPerVertex: Array(repeating: 1, count: 6), regionShape: [0],
            nozzle: .init(base: .zero, axis: SIMD2(0,-1), isTied: true, lipWidth: 0.01), contactNormals: [],
            isSelected: false, isGrabbed: false, isPinned: false, isAutoInflating: false,
            pressureDeltaPa: 0, totalMoles: 1, fillRatio: 1, dominantSpecies: .air, centroid: .zero)
        snapshot.selectedHoleRenderPayload = payload
        return (snapshot, binding)
    }
    func testUploadedPairedBuffersSurviveSameShapeTopologyChange() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "Metal is required, not a skipped pass")
        let (a, ab) = try fixture(extra: false), (b, bb) = try fixture(extra: true)
        let first = try SelectedHoleRenderUpload(snapshot: a, expected: ab, registeredAtlasIdentity: "atlas", device: device)
        let second = try SelectedHoleRenderUpload(snapshot: b, expected: bb, registeredAtlasIdentity: "atlas", device: device)
        for upload in [first, second] {
            let vertices = upload.vertexBuffer.contents().bindMemory(to: BalloonMeshBuffers.Vertex.self, capacity: upload.vertexCount)
            let indices = upload.indexBuffer.contents().bindMemory(to: UInt32.self, capacity: upload.indexCount)
            for i in 0..<upload.vertexCount { XCTAssertEqual(vertices[i], upload.vertices[i]) }
            for i in 0..<upload.indexCount { XCTAssertEqual(indices[i], upload.indices[i]) }
        }
        XCTAssertEqual(first.vertexCount, 6); XCTAssertEqual(second.vertexCount, 7)
        XCTAssertEqual(first.indexCount, 3); XCTAssertEqual(second.indexCount, 6)
        XCTAssertFalse(first.indexBuffer === second.indexBuffer)
        XCTAssertEqual(a.vertices, b.vertices)
    }
    func testUploadRejectsStaleBindingWrongAtlasAndPhysicalMutation() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice(), "Metal is required")
        let (a, ab) = try fixture(extra: false), (_, bb) = try fixture(extra: true)
        XCTAssertThrowsError(try SelectedHoleRenderUpload(snapshot: a, expected: bb, registeredAtlasIdentity: "atlas", device: device))
        XCTAssertThrowsError(try SelectedHoleRenderUpload(snapshot: a, expected: ab, registeredAtlasIdentity: "wrong", device: device))
        var changed = a; changed.vertices[0].x = 42
        XCTAssertThrowsError(try SelectedHoleRenderUpload(snapshot: changed, expected: ab, registeredAtlasIdentity: "atlas", device: device))
    }
}
