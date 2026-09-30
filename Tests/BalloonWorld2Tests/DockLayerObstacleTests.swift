import Foundation
import XCTest
import BalloonCore
@testable import BalloonWorld2

final class DockLayerObstacleTests: XCTestCase {
    private func asset() throws -> BalloonMeshAsset {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        return try BalloonMeshAsset.load(Data(contentsOf: root.appendingPathComponent("Resources/meshes/round.balloonmesh")))
    }

    func testDefaultWindowFlagAndStreamPreserveAllLayerPolicy() throws {
        let rectangle = WindowRectangle(left: -1, right: -0.9, bottom: -1, top: 1)
        let ordinary = KinematicWindow(radius: 0, keyframes: [.init(time: 0, rectangle: rectangle)])
        XCTAssertFalse(ordinary.blocksAllBalloonLayers)
        var config = WorldConfiguration()
        var dock = ordinary
        dock.blocksAllBalloonLayers = true
        config.windows = [dock]
        var world = try World(bodies: [], configuration: config)
        try world.streamWindow(at: 0, rectangle: rectangle, until: 1.0 / 240)
        XCTAssertTrue(world.configuration.windows[0].blocksAllBalloonLayers)
        XCTAssertFalse(WindowObstacle(id: 20, frame: BoardRect(x: 0, y: 0, width: 1, height: 1)).blocksAllBalloonLayers)
    }

    func testRealRoundBehindAndFrontBallArePushedByExpandingDockWithoutCrossing() throws {
        let asset = try asset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        settings.windowFrictionSlider = 0
        settings.balloonFrictionSlider = 0
        let outline = Array(asset.keyframes.standard.prefix(asset.vertexCount))
        let left = try XCTUnwrap(outline.map(\.x).min())
        let bottom = try XCTUnwrap(outline.map(\.y).min()) - 0.02
        let top = try XCTUnwrap(outline.map(\.y).max()) + 0.02
        let initial = BoardRect(x: left - 0.04 - 0.00003, y: bottom, width: 0.04, height: top - bottom)
        for layer in [BalloonLayer.behind, .front] {
            let scene = try World2FixedScene(bodies: [.init(id: 73, asset: asset, layer: layer, layerIsExplicit: true)], settings: settings, obstacles: ObstacleSnapshot(windows: [.init(id: 20, frame: initial, blocksAllBalloonLayers: true)]), automaticSeedDeferralEnabled: false)
            let ordinary = try World2FixedScene(bodies: [.init(id: 73, asset: asset, layer: layer, layerIsExplicit: true)], settings: settings, obstacles: ObstacleSnapshot(windows: [.init(id: 20, frame: initial)]), automaticSeedDeferralEnabled: false)
            // A disabled Dock filter sends no physical obstacle. Compare it to the excluded ordinary-window scene.
            let filtered = try World2FixedScene(bodies: [.init(id: 73, asset: asset, layer: layer, layerIsExplicit: true)], settings: settings, obstacles: .empty, automaticSeedDeferralEnabled: false)
            let start = scene.snapshot().bodies[0].massCentroid.x
            var previous = initial
            var contactFrames = 0
            for index in 1...60 {
                let current = BoardRect(x: initial.minX, y: bottom, width: initial.width + Double(index) * 0.000002, height: initial.height)
                let dock = WindowObstacle(id: 20, frame: current, previousFrame: previous, blocksAllBalloonLayers: true)
                let normal = WindowObstacle(id: 20, frame: current, previousFrame: previous)
                let result = try scene.step(realElapsed: 1.0 / 240, obstacles: ObstacleSnapshot(windows: [dock]))
                let excluded = try ordinary.step(realElapsed: 1.0 / 240, obstacles: ObstacleSnapshot(windows: [normal]))
                let none = try filtered.step(realElapsed: 1.0 / 240, obstacles: .empty)
                XCTAssertEqual(result.substeps, 1)
                XCTAssertGreaterThan(result.committedSegments, 0)
                XCTAssertEqual(result.worldTime, Double(index) / 240, accuracy: 1e-12)
                XCTAssertEqual(result.bodies[0].layer, layer)
                XCTAssertEqual(result.windows.map(\.id), [20])
                XCTAssertTrue(result.windows[0].blocksAllBalloonLayers)
                XCTAssertEqual(result.admittedWindowCount, 1, "Dock must retain admission and CCD")
                XCTAssertGreaterThanOrEqual(try XCTUnwrap(result.bodies[0].boundaryPositions.map(\.x).min()), current.maxX, "committed outline must not cross Dock")
                XCTAssertEqual(excluded.admittedWindowCount, 0)
                XCTAssertEqual(excluded.bodies, none.bodies, "ordinary normal window and filter-disabled Dock must remain excluded")
                if result.bodies[0].contactNormals.contains(where: { $0.windowID == 20 }) { contactFrames += 1 }
                previous = current
            }
            XCTAssertGreaterThan(scene.snapshot().bodies[0].massCentroid.x - start, 0.00001, "Dock expansion must physically displace \(layer)")
            XCTAssertGreaterThan(contactFrames, 0, "physical normals keep the real CG window identity")
        }
    }

    func testFlagUpdateRestartsSameStableWindowWithoutDuplicatingID() throws {
        let asset = try asset()
        var settings = PhysicsSettings()
        settings.gravity = 0
        let frame = BoardRect(x: 1, y: -1, width: 0.04, height: 2)
        let scene = try World2FixedScene(bodies: [.init(id: 1, asset: asset, layer: .behind, layerIsExplicit: true)], settings: settings, obstacles: ObstacleSnapshot(windows: [.init(id: 44, frame: frame)]))
        XCTAssertFalse(scene.snapshot().windows[0].blocksAllBalloonLayers)
        let enabled = try scene.step(realElapsed: 1.0 / 240, obstacles: ObstacleSnapshot(windows: [.init(id: 44, frame: frame, previousFrame: frame, blocksAllBalloonLayers: true)]))
        XCTAssertEqual(enabled.windows.map(\.id), [44])
        XCTAssertTrue(enabled.windows[0].blocksAllBalloonLayers)
        let disabled = try scene.step(realElapsed: 1.0 / 240, obstacles: .empty)
        XCTAssertTrue(disabled.windows.isEmpty)
    }
}
