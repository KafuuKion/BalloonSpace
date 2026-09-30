import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class WindowContactRenderGeometryTests: XCTestCase {
    private func asset(_ shape: String) throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
        return try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/\(shape).balloonmesh")))
    }

    private func source(_ asset: BalloonMeshAsset) throws -> BalloonSnapshot {
        var settings = PhysicsSettings()
        settings.gravity = 0
        let scene = try World2FixedScene(bodies: [.init(id: 73, asset: asset)], settings: settings)
        // The production Scene, not the test, supplies the solved-geometry flag.
        return try XCTUnwrap(scene.renderSnapshotBalloons().first)
    }

    private func staleContact(_ snapshot: BalloonSnapshot, asset: BalloonMeshAsset) throws -> (BalloonSnapshot, WindowObstacle, Int) {
        var result = snapshot
        let vertex = try XCTUnwrap((0..<asset.vertexCount).first { !asset.nozzle.vertices.contains($0) })
        let point = result.vertices[vertex]
        let previous = BoardRect(x: Double(point.x) - 0.04, y: Double(point.y) - 0.01, width: 0.02, height: 0.02)
        let moved = BoardRect(x: Double(point.x) - 0.01, y: Double(point.y) - 0.01, width: 0.02, height: 0.02)
        result.contactNormals = [ContactNormalSnapshot(vertex: vertex, normal: SIMD2(1, 0), windowID: 20)]
        return (result, WindowObstacle(id: 20, frame: moved, previousFrame: previous), vertex)
    }

    func testAcceptedBunnyAndHeartGeometryIgnoresNewWindowSinglePointProjection() throws {
        for shape in ["bunny", "heart"] {
            let asset = try asset(shape)
            let original = try source(asset)
            XCTAssertTrue(original.windowContactGeometrySolved)
            let (snapshot, moved, vertex) = try staleContact(original, asset: asset)
            let point = snapshot.vertices[vertex]
            XCTAssertLessThan(moved.sdf.evaluate(Vector2(x: Double(point.x), y: Double(point.y))).0, 0)
            let withWindow = BalloonMeshBuffers.build(snapshot: snapshot, asset: asset, windows: [moved])
            let withoutWindow = BalloonMeshBuffers.build(snapshot: snapshot, asset: asset, windows: [])
            XCTAssertEqual(Array(withWindow.vertices.prefix(asset.vertexCount).map(\.position)), original.vertices, shape)
            XCTAssertEqual(withWindow, withoutWindow, "\(shape): interior geometry and normals must also use the accepted boundary")
            XCTAssertEqual(snapshot.contactNormals.count, 1, "real force-normal data must remain available")
            XCTAssertEqual(snapshot.vertices, original.vertices)

            // Red control: the old legacy path really changes this fixture.
            var legacy = snapshot
            legacy.windowContactGeometrySolved = false
            let old = BalloonMeshBuffers.build(snapshot: legacy, asset: asset, windows: [moved])
            XCTAssertNotEqual(old.vertices[vertex].position, snapshot.vertices[vertex], shape)
        }
    }

    func testLegacyDefaultKeepsItsSingleContactProjection() throws {
        for shape in ["bunny", "heart"] {
            let asset = try asset(shape)
            let (oldSnapshot, moved, vertex) = try staleContact(try source(asset), asset: asset)
            // Omit the new field exactly as existing legacy constructor sites do.
            let legacy = BalloonSnapshot(id: oldSnapshot.id, shape: oldSnapshot.shape, color: oldSnapshot.color, layer: oldSnapshot.layer,
                vertices: oldSnapshot.vertices, loopSizes: oldSnapshot.loopSizes, lambdaPerVertex: oldSnapshot.lambdaPerVertex,
                regionShape: oldSnapshot.regionShape, nozzle: oldSnapshot.nozzle, contactNormals: oldSnapshot.contactNormals,
                isSelected: oldSnapshot.isSelected, isGrabbed: oldSnapshot.isGrabbed, isPinned: oldSnapshot.isPinned,
                isAutoInflating: oldSnapshot.isAutoInflating, pressureDeltaPa: oldSnapshot.pressureDeltaPa,
                totalMoles: oldSnapshot.totalMoles, fillRatio: oldSnapshot.fillRatio, dominantSpecies: oldSnapshot.dominantSpecies,
                centroid: oldSnapshot.centroid)
            XCTAssertFalse(legacy.windowContactGeometrySolved)
            let buffers = BalloonMeshBuffers.build(snapshot: legacy, asset: asset, windows: [moved])
            let p = legacy.vertices[vertex]
            let distance = moved.sdf.evaluate(Vector2(x: Double(p.x), y: Double(p.y))).0
            XCTAssertLessThan(distance, 0)
            let expected = SIMD2(Float(Double(p.x) - distance + 1e-4), p.y)
            XCTAssertEqual(buffers.vertices[vertex].position, expected)
            for i in 0..<asset.vertexCount where i != vertex {
                XCTAssertEqual(buffers.vertices[i].position, legacy.vertices[i], "only the old contact vertex is projected")
            }
        }
    }

    func testNormalWorldStillSolvesTheWholeWindowSideBeforeRendering() throws {
        let asset = try asset("round")
        let outline = Array(asset.keyframes.standard.prefix(asset.vertexCount))
        let left = try XCTUnwrap(outline.map(\.x).min())
        let bottom = try XCTUnwrap(outline.map(\.y).min()) - 0.02
        let top = try XCTUnwrap(outline.map(\.y).max()) + 0.02
        let initial = BoardRect(x: left - 0.04 - 0.00003, y: bottom, width: 0.04, height: top - bottom)
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.windowFrictionSlider = 0
        settings.balloonFrictionSlider = 0
        let scene = try World2FixedScene(bodies: [.init(id: 73, asset: asset)], settings: settings,
            obstacles: ObstacleSnapshot(windows: [.init(id: 20, frame: initial)]), automaticSeedDeferralEnabled: false)
        let startingCenter = scene.snapshot().bodies[0].massCentroid.x
        var previous = initial
        var physicalContactCount = 0
        // Cross the initial 30-micrometre gap with the established 2-micrometre
        // fixture increment; do not turn this render regression into a pressure run.
        for index in 1...18 {
            let current = BoardRect(x: initial.minX, y: bottom,
                width: initial.width + Double(index) * 0.000002, height: initial.height)
            let window = WindowObstacle(id: 20, frame: current, previousFrame: previous)
            let frame = try scene.step(realElapsed: 1.0 / 240, obstacles: ObstacleSnapshot(windows: [window]))
            XCTAssertEqual(frame.substeps, 1)
            XCTAssertGreaterThan(frame.committedSegments, 0)
            XCTAssertEqual(frame.worldTime, Double(index) / 240, accuracy: 1e-12)
            XCTAssertEqual(frame.admittedWindowCount, 1)
            XCTAssertGreaterThanOrEqual(try XCTUnwrap(frame.bodies[0].boundaryPositions.map(\.x).min()), current.maxX)
            let snapshot = try XCTUnwrap(scene.renderSnapshotBalloons().first)
            XCTAssertTrue(snapshot.windowContactGeometrySolved)
            XCTAssertEqual(snapshot.contactNormals, frame.bodies[0].contactNormals)
            physicalContactCount += snapshot.contactNormals.filter { $0.windowID == 20 }.count
            let buffers = BalloonMeshBuffers.build(snapshot: snapshot, asset: asset, windows: [window])
            XCTAssertEqual(Array(buffers.vertices.prefix(asset.vertexCount).map(\.position)), snapshot.vertices)
            previous = current
        }
        XCTAssertGreaterThan(physicalContactCount, 0)
        XCTAssertGreaterThan(scene.snapshot().bodies[0].massCentroid.x, startingCenter)
    }
}
