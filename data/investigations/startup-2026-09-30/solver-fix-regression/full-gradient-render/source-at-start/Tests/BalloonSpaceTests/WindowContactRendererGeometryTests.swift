import Foundation
import XCTest
import BalloonCore
import BalloonWorld2
@testable import BalloonSpace

final class WindowContactRendererGeometryTests: XCTestCase {
    func testProductionPhysicalBoundaryUsesAcceptedSceneGeometry() throws {
        // prepareGeometry is CPU-only, but the existing renderer constructor needs
        // a Metal device/pipeline. No surface, drawable, or GPU submission is used.
        guard let renderer = BalloonRenderer() else { throw XCTSkip("Metal renderer unavailable") }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        for shape in ["bunny", "heart"] {
            let asset = try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/\(shape).balloonmesh")))
            var settings = PhysicsSettings()
            settings.gravity = 0
            let scene = try World2FixedScene(bodies: [.init(id: 73, asset: asset)], settings: settings)
            var snapshot = try XCTUnwrap(scene.renderSnapshotBalloons().first)
            XCTAssertTrue(snapshot.windowContactGeometrySolved, "the real Scene must supply this contract")
            let vertex = try XCTUnwrap((0..<asset.vertexCount).first { !asset.nozzle.vertices.contains($0) })
            let p = snapshot.vertices[vertex]
            snapshot.contactNormals = [.init(vertex: vertex, normal: SIMD2(1, 0), windowID: 20)]
            let moved = WindowObstacle(id: 20,
                frame: BoardRect(x: Double(p.x) - 0.01, y: Double(p.y) - 0.01, width: 0.02, height: 0.02),
                previousFrame: BoardRect(x: Double(p.x) - 0.04, y: Double(p.y) - 0.01, width: 0.02, height: 0.02))
            XCTAssertLessThan(moved.sdf.evaluate(Vector2(x: Double(p.x), y: Double(p.y))).0, 0)
            let mesh = BalloonRenderMesh.build(asset: asset, level: renderer.subdivisionLevel)
            let actual = renderer.prepareGeometry(snapshot: snapshot, asset: asset, mesh: mesh, windows: [moved])
            let accepted = renderer.prepareGeometry(snapshot: snapshot, asset: asset, mesh: mesh, windows: [])
            XCTAssertEqual(actual.physicalBoundary, snapshot.vertices)
            XCTAssertEqual(actual.physicalBoundary, accepted.physicalBoundary)
            XCTAssertEqual(actual.vertices, accepted.vertices, "visual smoothing still runs, using the same accepted boundary")
            XCTAssertEqual(actual.outlineVertices, accepted.outlineVertices)
            XCTAssertEqual(snapshot.contactNormals.count, 1)
            var legacy = snapshot
            legacy.windowContactGeometrySolved = false
            let redControl = renderer.prepareGeometry(snapshot: legacy, asset: asset, mesh: mesh, windows: [moved])
            XCTAssertNotEqual(redControl.physicalBoundary[vertex], snapshot.vertices[vertex], "the old path must exercise the defect")
        }
    }
}
